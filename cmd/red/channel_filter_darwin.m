#import "channel_filter.h"
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import "channel_math.h"

static NSArray<NSNumber *> *DisplayIDs(void) {
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(0, NULL, &count) != kCGErrorSuccess) return @[];
    CGDirectDisplayID *ids = calloc(MAX(count,1), sizeof(CGDirectDisplayID));
    if (CGGetOnlineDisplayList(count, ids, &count) != kCGErrorSuccess) { free(ids); return @[]; }
    NSMutableArray *result = [NSMutableArray array];
    for (uint32_t i=0; i<count; i++) {
        if (CGDisplayMirrorsDisplay(ids[i]) == kCGNullDirectDisplay) [result addObject:@(ids[i])];
    }
    free(ids);
    return result;
}

@interface RedDisplay : NSObject
@property CGDirectDisplayID displayID;
@property NSString *identity;
@property NSData *red;
@property NSData *green;
@property NSData *blue;
@property BOOL applied;
@property NSMutableData *greenOutput;
@property NSMutableData *blueOutput;
- (void)prepareGreenGain:(double)greenGain blueGain:(double)blueGain;
@end
@implementation RedDisplay
- (void)prepareGreenGain:(double)greenGain blueGain:(double)blueGain {
    if(self.greenOutput.length!=self.green.length) self.greenOutput=[NSMutableData dataWithLength:self.green.length];
    if(self.blueOutput.length!=self.blue.length) self.blueOutput=[NSMutableData dataWithLength:self.blue.length];
    const CGGammaValue *green=self.green.bytes,*blue=self.blue.bytes;
    CGGammaValue *gp=self.greenOutput.mutableBytes,*bp=self.blueOutput.mutableBytes;
    NSUInteger count=self.green.length/sizeof(CGGammaValue);
    // Always scale the captured baseline, never the previous frame's output.
    for(NSUInteger i=0;i<count;i++) {gp[i]=green[i]*greenGain;bp[i]=blue[i]*blueGain;}
}
@end

@interface RedChannelFilter ()
@property NSMutableDictionary<NSNumber *, RedDisplay *> *baselines;
@property double lastAmount;
@property NSTimer *transitionTimer;
@property double transitionFrom;
@property double transitionTarget;
@property NSTimeInterval transitionStart;
@property NSTimeInterval transitionDuration;
@property (readwrite, copy) NSString *error;
@end
@implementation RedChannelFilter
- (instancetype)init {
    if ((self=[super init])) { _baselines=[NSMutableDictionary dictionary]; _lastAmount=-1; _greenMidpoint=.5; _blueMidpoint=.5; _dirty=YES; _error=@""; }
    return self;
}
- (void)apply:(double)amount force:(BOOL)force {
    if (!force && !self.dirty && fabs(amount-self.lastAmount)<0.00001) return;
    NSArray *ids=DisplayIDs();
    NSMutableArray *errors=[NSMutableArray array];
    for (NSNumber *key in self.baselines.allKeys) if (![ids containsObject:key]) [self.baselines removeObjectForKey:key];
    if (!ids.count) [errors addObject:@"No connected displays are available."];
    for (NSNumber *key in ids) {
        CGDirectDisplayID displayID=key.unsignedIntValue;
        CFUUIDRef uuid=CGDisplayCreateUUIDFromDisplayID(displayID);
        NSString *identity=uuid ? CFBridgingRelease(CFUUIDCreateString(NULL,uuid)) : key.stringValue;
        if (uuid) CFRelease(uuid);
        RedDisplay *base=self.baselines[key];
        if (base && ![base.identity isEqual:identity]) { [self.baselines removeObjectForKey:key]; base=nil; }
        // A paused app never captures tables, and never writes unless restoring its own effect.
        if (amount==0 && (!base || !base.applied)) continue;
        if (!base) {
            uint32_t capacity=CGDisplayGammaTableCapacity(displayID), count=0;
            if (capacity==0 || capacity>65536) { [errors addObject:[NSString stringWithFormat:@"Display %@ does not expose a usable color table.",key]]; continue; }
            NSMutableData *r=[NSMutableData dataWithLength:capacity*sizeof(CGGammaValue)];
            NSMutableData *g=[NSMutableData dataWithLength:capacity*sizeof(CGGammaValue)];
            NSMutableData *b=[NSMutableData dataWithLength:capacity*sizeof(CGGammaValue)];
            CGError e=CGGetDisplayTransferByTable(displayID,capacity,r.mutableBytes,g.mutableBytes,b.mutableBytes,&count);
            if (e!=kCGErrorSuccess || !count) { [errors addObject:[NSString stringWithFormat:@"Cannot read display %@ colors (%d).",key,e]]; continue; }
            r.length=g.length=b.length=count*sizeof(CGGammaValue);
            base=[RedDisplay new];base.displayID=displayID;base.identity=identity;base.red=r;base.green=g;base.blue=b;
            self.baselines[key]=base;
        }
        [base prepareGreenGain:ChannelGain(amount,self.greenMidpoint) blueGain:ChannelGain(amount,self.blueMidpoint)];
        uint32_t count=(uint32_t)(base.green.length/sizeof(CGGammaValue));
        CGError e=CGSetDisplayTransferByTable(displayID,count,base.red.bytes,base.greenOutput.bytes,base.blueOutput.bytes);
        if (e!=kCGErrorSuccess) [errors addObject:[NSString stringWithFormat:@"Cannot update display %@ (%d).",key,e]];
        else {
            base.applied=amount>0;
            if (amount==0) [self.baselines removeObjectForKey:key];
        }
    }
    self.error=[errors componentsJoinedByString:@"\n"];
    self.lastAmount=amount;
    self.dirty=errors.count>0;
}
// Match CSS ease-in-out: cubic-bezier(0.42, 0, 0.58, 1).
static double TintEaseInOut(double progress) {
    if (progress<=0) return 0;
    if (progress>=1) return 1;
    double low=0, high=1;
    for (int i=0;i<20;i++) {
        double t=(low+high)/2, inverse=1-t;
        double x=3*inverse*inverse*t*0.42+3*inverse*t*t*0.58+t*t*t;
        if (x<progress) low=t; else high=t;
    }
    double t=(low+high)/2;
    return 3*(1-t)*t*t+t*t*t;
}
- (void)beginPreview {
    [self cancelTransition];
    self.transitionFrom=fmax(0,self.lastAmount);
}
- (void)applyPreview:(double)amount progress:(double)progress force:(BOOL)force {
    [self apply:self.transitionFrom+(amount-self.transitionFrom)*TintEaseInOut(progress) force:force];
}
- (void)transitionTo:(double)amount force:(BOOL)force {
    amount=fmax(0,fmin(1,amount));
    // Repeated schedule ticks must not restart an in-flight transition.
    if (self.transitionTimer && fabs(amount-self.transitionTarget)<0.00001) {
        if (force || self.dirty) [self apply:fmax(0,self.lastAmount) force:YES];
        return;
    }
    [self.transitionTimer invalidate];self.transitionTimer=nil;
    double current=fmax(0,self.lastAmount);
    if (fabs(amount-current)<0.00001) { [self apply:amount force:force];return; }
    self.transitionFrom=current;self.transitionTarget=amount;
    // Ordinary changes use the same short transition in either direction.
    self.transitionDuration=0.15;
    self.transitionStart=NSProcessInfo.processInfo.systemUptime;
    if (force || self.dirty) [self apply:current force:YES];
    __weak RedChannelFilter *weakSelf=self;
    self.transitionTimer=[NSTimer timerWithTimeInterval:1.0/60.0 repeats:YES block:^(NSTimer *timer) {
        RedChannelFilter *owner=weakSelf;
        if (!owner) {[timer invalidate];return;}
        double progress=(NSProcessInfo.processInfo.systemUptime-owner.transitionStart)/owner.transitionDuration;
        double amount=progress>=1 ? owner.transitionTarget : owner.transitionFrom+(owner.transitionTarget-owner.transitionFrom)*TintEaseInOut(progress);
        [owner apply:amount force:progress>=1];
        if (progress>=1 || owner.error.length) {
            [timer invalidate];owner.transitionTimer=nil;
        }
    }];
    self.transitionTimer.tolerance=0.001;
    [[NSRunLoop mainRunLoop] addTimer:self.transitionTimer forMode:NSRunLoopCommonModes];
}
- (void)cancelTransition {
    [self.transitionTimer invalidate];self.transitionTimer=nil;
}
- (void)restore {
    [self.transitionTimer invalidate];self.transitionTimer=nil;
    [self apply:0 force:YES];
}
- (void)shutdown {
    [self restore];
    if (self.error.length && self.baselines.count) CGDisplayRestoreColorSyncSettings();
}
@end

int RedChannelFilterDiagnose(void) {
    @autoreleasepool {
        NSArray *ids=DisplayIDs();printf("Connected independent displays: %lu\n",(unsigned long)ids.count);
        for (NSNumber *key in ids) {
            CGDirectDisplayID display=key.unsignedIntValue;
            uint32_t capacity=CGDisplayGammaTableCapacity(display),count=0;
            CGGammaValue *r=calloc(MAX(capacity,1),sizeof(CGGammaValue)),*g=calloc(MAX(capacity,1),sizeof(CGGammaValue)),*b=calloc(MAX(capacity,1),sizeof(CGGammaValue));
            CGError err=CGGetDisplayTransferByTable(display,capacity,r,g,b,&count);
            printf("Display %u: %zux%zu, built-in=%d, capacity=%u, samples=%u, read status=%d\n",display,CGDisplayPixelsWide(display),CGDisplayPixelsHigh(display),CGDisplayIsBuiltin(display),capacity,count,err);
            free(r);free(g);free(b);
        }
        return ids.count ? 0 : 1;
    }
}
void RedChannelFilterReset(void) { CGDisplayRestoreColorSyncSettings(); }
