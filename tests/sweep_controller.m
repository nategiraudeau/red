#import "../cmd/red/channel_filter_darwin.m"
#import "../cmd/red/backdrop_filter_darwin.m"
#import "../cmd/red/overlay_webview_darwin.m"
#import "../cmd/red/sweep_controller_darwin.m"
#include <assert.h>

@interface SweepGamma : RedChannelFilter
@property double applied;
@end
@implementation SweepGamma
- (void)apply:(double)amount force:(BOOL)force {self.applied=amount;}
@end
@interface SweepBackdrop : RedBackdropFilter
@property double green;
@property double blue;
@property double blur;
@end
@implementation SweepBackdrop
- (void)applyConfiguration:(RedBackdropConfiguration *)config {self.state=[config copy];}
- (void)disable {self.state.enabled=NO;}
- (void)applySweepFrame:(NSDictionary *)frame displayID:(NSNumber *)display greenGain:(double)green blueGain:(double)blue blurRadius:(double)blur {
    self.green=green;self.blue=blue;self.blur=blur;
}
@end
@interface SweepScreen : NSObject
@property NSDictionary *deviceDescription;
@end
@implementation SweepScreen
@end
@interface SweepWindow : NSObject
@property SweepScreen *screen;
@end
@implementation SweepWindow
@end
@interface SweepView : NSObject
@property BOOL readyForSweep;
@property SweepWindow *window;
@property (copy) void (^frame)(NSDictionary *);
@property (copy) void (^completion)(void);
@property double start;
@property BOOL cancelled;
@end
@implementation SweepView
- (BOOL)animateChannelAt:(double)start frame:(void (^)(NSDictionary *))frame completion:(void (^)(void))completion {
    self.start=start;self.frame=frame;self.completion=completion;return YES;
}
- (void)setChannelEnabled:(BOOL)enabled animate:(BOOL)animate {self.cancelled=!enabled;}
@end
static SweepView *View(NSNumber *display) {
    SweepView *view=[SweepView new];view.readyForSweep=YES;view.window=[SweepWindow new];
    view.window.screen=[SweepScreen new];view.window.screen.deviceDescription=@{@"NSScreenNumber":display};return view;
}
static NSDictionary *Frame(double elapsed,BOOL handoff) {
    return @{@"elapsedMs":@(elapsed),@"durationMs":@1000,@"totalDurationMs":@2500,@"finished":@(elapsed>=2500),@"channelProgress":@(handoff?1:.5),@"blurIntensity":@(elapsed>=2100?0:.15),@"handoff":@(handoff)};
}
int main(void) {@autoreleasepool {
    SweepGamma *gamma=[SweepGamma new];SweepBackdrop *backdrop=[SweepBackdrop new];
    RedSweepController *sweep=[[RedSweepController alloc] initWithChannel:gamma backdrop:backdrop];
    [sweep setTargetIntensity:.8 greenMidpoint:.7 blueMidpoint:.3];
    SweepView *a=View(@1),*b=View(@2);
    assert(([sweep beginWithViews:(id)@[a,b]] && gamma.applied==0 && a.start==b.start));
    a.frame(Frame(50,NO));assert(fabs(backdrop.green-ChannelGain(.4,.7))<1e-9 && backdrop.blur==3);
    [sweep setTargetIntensity:.6 greenMidpoint:.6 blueMidpoint:.2];
    assert(fabs(backdrop.blue-ChannelGain(.3,.2))<1e-9);
    a.frame(Frame(100,YES));assert(sweep.active && gamma.applied==0);
    b.frame(Frame(100,YES));assert(sweep.active && sweep.handoffTimer && gamma.applied==0);
    sweep.handoffStart=NSProcessInfo.processInfo.systemUptime-.3;[sweep handoffTick];
    assert(gamma.applied>.29 && gamma.applied<.31 && !backdrop.channelRetired);
    assert(fabs(backdrop.green*ChannelGain(gamma.applied,.6)-ChannelGain(.6,.6))<1e-9);
    assert(fabs(backdrop.blue*ChannelGain(gamma.applied,.2)-ChannelGain(.6,.2))<1e-9);
    sweep.handoffStart=NSProcessInfo.processInfo.systemUptime-.6;[sweep handoffTick];
    assert(!sweep.handoffTimer && gamma.applied==.6 && backdrop.green==1 && backdrop.channelRetired);
    a.frame(Frame(2500,YES));b.frame(Frame(2500,YES));assert(!sweep.active && !backdrop.configuration.enabled && gamma.applied==.6 && !sweep.watchdog);
    assert([sweep beginWithViews:(id)@[a]]);void (^stale)(NSDictionary *)=a.frame;
    [sweep cancel];assert(a.cancelled && !sweep.active && !sweep.watchdog);
    assert([sweep beginWithViews:(id)@[b]]);stale(Frame(100,YES));assert(sweep.active);
    [sweep.watchdog fire];assert(!sweep.active && gamma.applied==.6 && !backdrop.configuration.enabled);
    assert([sweep beginWithViews:(id)@[b]]);b.completion();assert(sweep.handoffTimer);
    sweep.handoffStart=NSProcessInfo.processInfo.systemUptime-.6;[sweep handoffTick];assert(!sweep.active);
    b.readyForSweep=NO;assert(![sweep beginWithViews:(id)@[b]]);
    NSMutableDictionary *geometry=[@{@"viewportWidth":@1000,@"viewportHeight":@800,@"height":@800,
        @"originX":@1640,@"originY":@400,@"radius":@400,@"channelRadius":@400,@"band":@240,@"settleProgress":@0} mutableCopy];
    assert(RedSweepAlpha(geometry,NO,1000,400)==0);
    geometry[@"radius"]=@1140;geometry[@"channelRadius"]=@1140;
    assert(RedSweepAlpha(geometry,NO,805,400)>.49 && RedSweepAlpha(geometry,NO,805,400)<.51);
    geometry[@"blurFrontRadius"]=@1140;geometry[@"blurRearRadius"]=@1060;
    assert(RedSweepAlpha(geometry,YES,580,400)==1);
    assert(RedSweepAlpha(geometry,YES,1000,400)>0);
    double before=RedSweepAlpha(geometry,YES,800,400);
    geometry[@"blurRearRadius"]=@1400;
    assert(RedSweepAlpha(geometry,YES,800,400)<before);
    // Moving the rear leaves the leading edge unchanged when they are apart.
    geometry[@"blurRearRadius"]=@1060;
    double front=RedSweepAlpha(geometry,YES,260,400);
    geometry[@"blurRearRadius"]=@1100;
    assert(RedSweepAlpha(geometry,YES,260,400)==front);
    geometry[@"settleProgress"]=@1;
    for(NSNumber *x in @[@0,@1000]) for(NSNumber *y in @[@0,@800]) {
        assert(RedSweepAlpha(geometry,NO,x.doubleValue,y.doubleValue)==1);

    }
    for(NSArray *size in @[@[@3440,@1440],@[@1200,@1920],@[@1512,@982]]) {
        double width=[size[0] doubleValue],height=[size[1] doubleValue];
        geometry[@"viewportWidth"]=@(width);geometry[@"viewportHeight"]=@(height);
        double ox=width+fmax(width*.45,height*.8),oy=height/2;
        geometry[@"originX"]=@(ox);geometry[@"originY"]=@(oy);
        geometry[@"channelRadius"]=@(hypot(ox,oy)+width*.58);
        geometry[@"settleProgress"]=@0;
        // Full coverage must come from sweep travel, before any settlement/handoff.
        for(int y=0;y<=20;y++) for(int x=0;x<=20;x++)
            assert(RedSweepAlpha(geometry,NO,width*x/20,height*y/20)==1);
        geometry[@"settleProgress"]=@1;
        for(int y=0;y<=20;y++) for(int x=0;x<=20;x++)
            assert(RedSweepAlpha(geometry,NO,width*x/20,height*y/20)==1);
        CALayer *mask=RedSweepMask(geometry,NO,CGSizeMake(width,height));
        assert(CGColorGetAlpha(mask.backgroundColor)==1 && !mask.contents);
        assert(CGRectEqualToRect(mask.frame,CGRectMake(0,0,width,height)));
    }
    // Compare every texture byte against the original scalar sampler across
    // moving fronts, opaque settlement, replayed frames, resizing and restarts.
    RedSweepMaskLayer *cached=[RedSweepMaskLayer layer];
    for(NSArray *size in @[@[@3440,@1440],@[@1200,@1920],@[@1512,@982]]) {
        double w=[size[0] doubleValue],h=[size[1] doubleValue];
        geometry[@"viewportWidth"]=@(w);geometry[@"viewportHeight"]=@(h);
        geometry[@"height"]=@(floor(h/16)*16);geometry[@"originX"]=@(w+fmax(w*.45,h*.8));geometry[@"originY"]=@(h/2);
        for(int effect=0;effect<2;effect++) for(int step=0;step<=12;step++) {
            geometry[@"channelRadius"]=@(step*w/4.0);geometry[@"blurFrontRadius"]=@(step*w/5.0);
            geometry[@"blurRearRadius"]=@(step*w/6.0);geometry[@"settleProgress"]=@(step==12 ? 1 : 0);
            assert([cached updateFrame:geometry blur:effect size:CGSizeMake(w,h)]);
            id contents=cached.contents;
            assert([cached updateFrame:geometry blur:effect size:CGSizeMake(w,h)] && cached.contents==contents);
            if(!effect && step==12) {assert(!contents && CGColorGetAlpha(cached.backgroundColor)==1);continue;}
            CGImageRef image=(__bridge CGImageRef)contents;
            CFDataRef data=CGDataProviderCopyData(CGImageGetDataProvider(image));
            const UInt8 *pixels=CFDataGetBytePtr(data);
            size_t width=CGImageGetWidth(image),height=CGImageGetHeight(image),stride=CGImageGetBytesPerRow(image);
            for(size_t y=0;y<height;y++) for(size_t x=0;x<width;x++) {
                uint8_t expected=(uint8_t)lround(255*RedSweepAlpha(geometry,effect,(x+.5)/width*w,(y+.5)/height*h));
                for(int channel=0;channel<4;channel++) assert(pixels[y*stride+x*4+channel]==expected);
            }
            CFRelease(data);
        }
    }
    geometry[@"settleProgress"]=@0;geometry[@"channelRadius"]=@1200;
    RedSweepMaskLayer *channelMask=[RedSweepMaskLayer layer],*blurMask=[RedSweepMaskLayer layer];
    CGSize maskSize=CGSizeMake(1512,982);
    assert([channelMask updateFrame:geometry blur:NO size:maskSize]);
    id channelContents=channelMask.contents;
    geometry[@"blurRearRadius"]=@800;geometry[@"radius"]=@700;
    assert([channelMask updateFrame:geometry blur:NO size:maskSize] && channelMask.contents==channelContents);
    assert([blurMask updateFrame:geometry blur:YES size:maskSize]);
    id blurContents=blurMask.contents;
    geometry[@"channelRadius"]=@1300;geometry[@"settleProgress"]=@1;
    assert([blurMask updateFrame:geometry blur:YES size:maskSize] && blurMask.contents==blurContents);
    geometry[@"blurRearRadius"]=@900;
    assert([blurMask updateFrame:geometry blur:YES size:maskSize] && blurMask.contents!=blurContents);

    // Gamma outputs reuse storage but always derive from immutable baselines.
    CGGammaValue values[]={0,.1234567f,.5f,.9876543f,1};
    RedDisplay *display=[RedDisplay new];
    display.green=display.blue=[NSData dataWithBytes:values length:sizeof(values)];
    [display prepareGreenGain:.5 blueGain:.3];
    id greenStorage=display.greenOutput,blueStorage=display.blueOutput;
    for(NSNumber *gain in @[@.1,@.9,@0,@1,@.5]) {
        [display prepareGreenGain:gain.doubleValue blueGain:1-gain.doubleValue];
        assert(display.greenOutput==greenStorage && display.blueOutput==blueStorage);
        const CGGammaValue *green=display.greenOutput.bytes,*blue=display.blueOutput.bytes;
        for(int i=0;i<5;i++) {
            assert(green[i]==(CGGammaValue)(values[i]*gain.doubleValue));
            assert(blue[i]==(CGGammaValue)(values[i]*(1-gain.doubleValue)));
        }
        assert(memcmp(display.green.bytes,values,sizeof(values))==0 && memcmp(display.blue.bytes,values,sizeof(values))==0);
    }
    puts("Sweep: shared gains, multi-display barrier, cancellation, stale frames, watchdog, crescent masks and final coverage passed.");
}return 0;}
