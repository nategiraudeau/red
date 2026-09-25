#import "sweep_controller.h"
#import "channel_math.h"
#import <QuartzCore/QuartzCore.h>

@interface RedSweepController ()
@property RedChannelFilter *channel;
@property RedBackdropFilter *backdrop;
@property (readwrite) BOOL active;
@property NSArray<RedOverlayWebView *> *views;
@property NSMutableSet<NSNumber *> *pending;
@property NSMutableDictionary<NSNumber *,NSDictionary *> *frames;
@property NSMutableSet<NSNumber *> *channelPending;
@property BOOL channelHandedOff;
@property NSTimer *handoffTimer;
@property NSTimeInterval handoffStart;
@property NSTimeInterval sweepStart;
@property double handoffProgress;
@property NSUInteger generation;
@property NSTimer *watchdog;
@property NSTimeInterval deadline;
@property double target;
@property double green;
@property double blue;
@end
@implementation RedSweepController
- (instancetype)initWithChannel:(RedChannelFilter *)channel backdrop:(RedBackdropFilter *)backdrop {
    if((self=[super init])) {_channel=channel;_backdrop=backdrop;_pending=[NSMutableSet set];_channelPending=[NSMutableSet set];_frames=[NSMutableDictionary dictionary];}
    return self;
}
- (void)setTargetIntensity:(double)intensity greenMidpoint:(double)green blueMidpoint:(double)blue {
    self.target=fmax(0,fmin(1,intensity));self.green=green;self.blue=blue;
    if(self.active && self.handoffTimer) [self.channel apply:self.target*self.handoffProgress force:YES];
    if(self.active && self.channelHandedOff) [self.channel transitionTo:self.target force:NO];
    // Changes during a sweep use the same curves as the permanent filter.
    if(self.active) for(NSNumber *display in self.frames.allKeys) [self renderFrame:self.frames[display] display:display];
}
- (void)renderFrame:(NSDictionary *)frame display:(NSNumber *)display {
    double progress=fmax(0,fmin(1,[frame[@"channelProgress"] doubleValue]));
    if(self.handoffTimer) progress+=(1-progress)*self.handoffProgress;
    double intensity=(self.channelHandedOff ? 0 : self.target)*progress;
    double green=ChannelGain(intensity,self.green),blue=ChannelGain(intensity,self.blue);
    if(self.handoffTimer) {
        double gammaGreen=ChannelGain(self.target*self.handoffProgress,self.green);
        double gammaBlue=ChannelGain(self.target*self.handoffProgress,self.blue);
        green=gammaGreen>0 ? fmin(1,green/gammaGreen) : 1;
        blue=gammaBlue>0 ? fmin(1,blue/gammaBlue) : 1;
    }
    [self.backdrop applySweepFrame:frame displayID:display greenGain:green
        blueGain:blue blurRadius:20*fmax(0,fmin(.15,[frame[@"blurIntensity"] doubleValue]))];
}
- (void)armWatchdog {
    [self.watchdog invalidate];__weak RedSweepController *weakSelf=self;
    self.watchdog=[NSTimer timerWithTimeInterval:fmax(.01,self.deadline-NSProcessInfo.processInfo.systemUptime) repeats:NO block:^(NSTimer *timer) {
        [weakSelf finish];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.watchdog forMode:NSRunLoopCommonModes];
}
- (BOOL)beginWithViews:(NSArray<RedOverlayWebView *> *)views {
    [self cancel];
    NSMutableArray *ready=[NSMutableArray array];
    for(RedOverlayWebView *view in views) if(view.readyForSweep && view.window.screen.deviceDescription[@"NSScreenNumber"]) [ready addObject:view];
    if(!ready.count) return NO;
    self.views=ready;self.active=YES;NSUInteger generation=self.generation;
    RedBackdropConfiguration *config=[RedBackdropConfiguration new];config.enabled=YES;
    // Both layers start neutral; web frames supply shape and strength together.
    [self.backdrop applyConfiguration:config];
    if(!self.backdrop.configuration.enabled) {self.active=NO;self.views=nil;return NO;}
    [self.channel cancelTransition];[self.channel apply:0 force:YES];
    self.deadline=NSProcessInfo.processInfo.systemUptime+4;[self armWatchdog];
    self.sweepStart=NSProcessInfo.processInfo.systemUptime+.12;
    double startAt=(NSDate.date.timeIntervalSince1970+.12)*1000;
    for(RedOverlayWebView *view in ready) [self.pending addObject:view.window.screen.deviceDescription[@"NSScreenNumber"]];
    self.channelPending=[self.pending mutableCopy];
    __weak RedSweepController *weakSelf=self;
    for(RedOverlayWebView *view in ready) {
        NSNumber *display=view.window.screen.deviceDescription[@"NSScreenNumber"];
        BOOL started=[view animateChannelAt:startAt frame:^(NSDictionary *frame) {
            RedSweepController *owner=weakSelf;
            if(!owner.active || owner.generation!=generation) return;
            NSDictionary *previous=owner.frames[display];
            if(previous && [frame[@"elapsedMs"] doubleValue]<[previous[@"elapsedMs"] doubleValue]) return;
            owner.frames[display]=frame;[owner renderFrame:frame display:display];
            if(!owner.backdrop.configuration.enabled) {[owner finish];return;}
            if(!previous) {
                double deadline=NSProcessInfo.processInfo.systemUptime+([frame[@"totalDurationMs"] doubleValue]-[frame[@"elapsedMs"] doubleValue])/1000+1;
                if(deadline>owner.deadline) {owner.deadline=deadline;[owner armWatchdog];}
            }
            if([frame[@"handoff"] boolValue]) {
                [owner.channelPending removeObject:display];
                if(!owner.channelPending.count) [owner handoffChannel];
            }
            if([frame[@"finished"] boolValue]) {[owner.pending removeObject:display];if(!owner.pending.count && !owner.handoffTimer) [owner finish];}
        } completion:^{
            RedSweepController *owner=weakSelf;
            if(!owner.active || owner.generation!=generation) return;
            // Reduced motion, a navigation failure, or the normal handoff ACK.
            [owner.channelPending removeObject:display];
            if(!owner.channelPending.count) [owner handoffChannel];
            [owner.pending removeObject:display];if(!owner.pending.count && !owner.handoffTimer) [owner finish];
        }];
        if(!started) [self.pending removeObject:display];
    }
    if(!self.pending.count) [self finish];
    return self.active;
}
- (void)handoffChannel {
    if(self.channelHandedOff || self.handoffTimer || !self.active) return;
    self.handoffStart=self.frames.count ? self.sweepStart : NSProcessInfo.processInfo.systemUptime;
    for(NSDictionary *frame in self.frames.allValues)
        self.handoffStart=fmax(self.handoffStart,self.sweepStart+fmax(0,[frame[@"durationMs"] doubleValue]/1000-.9));
    self.handoffProgress=0;
    [self.channel cancelTransition];
    __weak RedSweepController *weakSelf=self;
    self.handoffTimer=[NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer) {
        [weakSelf handoffTick];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.handoffTimer forMode:NSRunLoopCommonModes];
}
- (void)handoffTick {
    double t=fmax(0,fmin(1,(NSProcessInfo.processInfo.systemUptime-self.handoffStart)/.6));
    self.handoffProgress=t*t*(3-2*t);
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(NSNumber *display in self.frames.allKeys) [self renderFrame:self.frames[display] display:display];
    [self.channel apply:self.target*self.handoffProgress force:YES];
    [CATransaction commit];[CATransaction flush];
    if(t>=1) {
        [self.handoffTimer invalidate];self.handoffTimer=nil;self.channelHandedOff=YES;
        [self.backdrop retireChannel];
        if(!self.pending.count) [self finish];
    }
}
- (void)finish {
    if(!self.active) return;
    [self.handoffTimer invalidate];self.handoffTimer=nil;
    self.active=NO;self.generation++;[self.watchdog invalidate];self.watchdog=nil;
    // One main-thread handoff: no second scheduled fade and no intentional
    // interval with both the full compositor tint and gamma tint in effect.
    [CATransaction begin];[CATransaction setDisableActions:YES];
    if(!self.channelHandedOff) {[self.channel cancelTransition];[self.channel apply:self.target force:YES];}
    [self.backdrop disable];[CATransaction commit];[CATransaction flush];
    [self.pending removeAllObjects];[self.frames removeAllObjects];self.views=nil;
}
- (void)cancel {
    [self.handoffTimer invalidate];self.handoffTimer=nil;self.handoffProgress=0;
    self.channelHandedOff=NO;[self.channelPending removeAllObjects];
    self.active=NO;self.generation++;[self.watchdog invalidate];self.watchdog=nil;
    for(RedOverlayWebView *view in self.views) [view setChannelEnabled:NO animate:NO];
    self.views=nil;[self.pending removeAllObjects];[self.frames removeAllObjects];[self.backdrop disable];
}
- (void)dealloc {[_watchdog invalidate];[_handoffTimer invalidate];}
@end
