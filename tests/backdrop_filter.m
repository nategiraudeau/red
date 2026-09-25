// Controller tests use in-memory surfaces, never desktop windows or display gamma.
#import "../cmd/red/backdrop_filter_darwin.m"
#include <assert.h>
@interface TestSurface : NSObject
@property RBEffect effect;
@property RBMask *effectMask;
@property RedSweepMaskLayer *sweepMask;
@property NSNumber *displayID;
@property BOOL hasSweepFilters;
@property double sweepGreen;
@property double sweepBlue;
@property double sweepBlur;
@property NSView *contentView;
@property BOOL closed;
@property CALayer *backdrop;
@property BOOL orderedOut;
- (void)orderOut:(id)sender;
- (void)close;
@end
@implementation TestSurface
- (void)close {self.closed=YES;}
- (void)orderOut:(id)sender {self.orderedOut=YES;}
@end
@interface TestBackdrop : RedBackdropFilter
@property NSUInteger builds;
@property NSUInteger renders;
@property NSUInteger subscriptions;
@end
@implementation TestBackdrop
- (void)rebuildSurfaces {
    self.builds++;[self closeSurfaces];
    for(RBEffect effect=RBEffectBlur;effect<=RBEffectChannel;effect++) {
        TestSurface *surface=[TestSurface new];surface.effect=effect;
        surface.backdrop=[CALayer layer];surface.displayID=@1;
        surface.effectMask=[RBMask new];surface.contentView=[[NSView alloc] initWithFrame:NSMakeRect(0,0,1000,800)];
        [self.windows addObject:(RBWindow *)(id)surface];
    }
    [self renderMask];
}
- (void)renderMask {self.renders++;[super renderMask];}
- (void)beginObserving {self.subscriptions++;}
@end
int main(void) {
    @autoreleasepool {
        RedBackdropFilter *dormant=[RedBackdropFilter new];
        assert(!dormant.configuration.enabled && dormant.windowCount==0 && !dormant.animating && !dormant.observing);
        RedBackdropConfiguration *config=dormant.configuration;
        config.greenGain=.2;config.blurRadius=15;
        config.channelMaskRect=CGRectMake(.1,.2,.6,.5);config.blurMaskRect=CGRectMake(.5,0,.5,1);
        config.channelFeatherPoints=40;config.blurFeatherPoints=120;
        [dormant applyConfiguration:config];
        [dormant animateChannelMaskToRect:CGRectMake(0,0,1,1) duration:2 easing:RedBackdropEasingSnap];
        assert(CGRectEqualToRect(dormant.configuration.blurMaskRect,config.blurMaskRect));
        [dormant animateBlurMaskToRect:CGRectMake(0,0,.5,1) duration:1 easing:RedBackdropEasingSmooth];
        [dormant refreshRequested:nil];
        assert(!dormant.animating && !dormant.refreshTimer && !dormant.observing && dormant.windowCount==0);
        assert(CGRectEqualToRect(dormant.configuration.channelMaskRect,CGRectMake(0,0,1,1)));
        assert(CGRectEqualToRect(dormant.configuration.blurMaskRect,CGRectMake(0,0,.5,1)));
        assert(dormant.configuration.channelFeatherPoints==40 && dormant.configuration.blurFeatherPoints==120);
        config.enabled=YES;config.blurMaskRect=CGRectZero;
        RedBackdropConfiguration *copy=dormant.configuration;copy.enabled=YES;copy.channelMaskRect=CGRectZero;
        assert(!dormant.configuration.enabled && !CGRectIsEmpty(dormant.configuration.channelMaskRect));
        assert(!CGRectIsEmpty(dormant.configuration.blurMaskRect));[dormant shutdown];

        TestBackdrop *filter=[TestBackdrop new];config=[RedBackdropConfiguration new];
        config.redGain=NAN;config.greenGain=-1;config.blueGain=2;config.blurRadius=INFINITY;
        config.channelMaskRect=CGRectMake(-1,.5,4,4);config.blurMaskRect=CGRectMake(.5,-1,4,.25);
        config.channelFeatherPoints=-1;config.blurFeatherPoints=5000;
        [filter applyConfiguration:config];assert(filter.builds==0 && filter.subscriptions==0);
        assert(filter.configuration.redGain==1 && filter.configuration.greenGain==0 && filter.configuration.blueGain==1);
        assert(filter.configuration.blurRadius==0);
        assert(CGRectEqualToRect(filter.configuration.channelMaskRect,CGRectMake(0,.5,1,.5)));
        assert(CGRectEqualToRect(filter.configuration.blurMaskRect,CGRectMake(.5,0,.5,.25)));
        assert(filter.configuration.channelFeatherPoints==0 && filter.configuration.blurFeatherPoints==1000);

        config=[RedBackdropConfiguration new];config.enabled=YES;
        config.channelMaskRect=CGRectMake(0,0,.5,1);config.blurMaskRect=CGRectMake(.25,.25,.5,.5);
        config.channelFeatherPoints=40;config.blurFeatherPoints=120;
        [filter applyConfiguration:config];assert(filter.builds==1 && filter.subscriptions==1 && filter.windowCount==2);
        TestSurface *blur=(id)filter.windows[0], *channel=(id)filter.windows[1];
        assert(blur.effect==RBEffectBlur && channel.effect==RBEffectChannel);
        assert(RBLevel(RBEffectBlur)<RBLevel(RBEffectChannel) && RBLevel(RBEffectChannel)<NSStatusWindowLevel);
        assert(CGRectEqualToRect(blur.effectMask.horizontal.frame,CGRectMake(250,200,500,400)));
        assert(CGRectEqualToRect(channel.effectMask.horizontal.frame,CGRectMake(0,0,500,800)));
        assert(fabs([blur.effectMask.horizontal.locations[16] doubleValue]-.24)<1e-9);
        assert(fabs([channel.effectMask.horizontal.locations[16] doubleValue]-.08)<1e-9);

        [filter animateChannelMaskToRect:CGRectMake(0,0,1,1) duration:1 easing:RedBackdropEasingLinear];
        NSTimer *shared=filter.animationTimer;
        [filter animateBlurMaskToRect:CGRectMake(0,0,1,1) duration:2 easing:RedBackdropEasingSmooth];
        assert(filter.animationTimer==shared && filter.channelMotion.active && filter.blurMotion.active);
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        filter.channelMotion.start=now-.5;filter.blurMotion.start=now-.5;[shared fire];
        assert(filter.channelMotion.current.size.width>.74 && filter.channelMotion.current.size.width<.76);
        assert(filter.blurMotion.current.size.width>.57 && filter.blurMotion.current.size.width<.59);
        assert(channel.effectMask.horizontal.frame.size.width>740 && channel.effectMask.horizontal.frame.size.width<760);
        assert(blur.effectMask.horizontal.frame.size.width>570 && blur.effectMask.horizontal.frame.size.width<590);

        // Retarget the channel mask without resetting the blur's target or clock.
        CGRect current=filter.channelMotion.current, blurTarget=filter.blurMotion.target;
        NSTimeInterval blurStart=filter.blurMotion.start;
        [filter animateChannelMaskToRect:CGRectMake(.2,.2,.4,.4) duration:1 easing:RedBackdropEasingSnap];
        assert(fabs(filter.channelMotion.from.size.width-current.size.width)<.01);
        assert(filter.blurMotion.start==blurStart && CGRectEqualToRect(filter.blurMotion.target,blurTarget));
        assert(filter.animationTimer==shared);
        [filter refreshRequested:nil];[filter.refreshTimer fire];
        assert(filter.builds==2 && filter.channelMotion.active && filter.blurMotion.active);
        assert(blur.closed && channel.closed); // both old surfaces were released

        filter.channelMotion.start=NSProcessInfo.processInfo.systemUptime-2;[shared fire];
        assert(!filter.channelMotion.active && filter.blurMotion.active && filter.animating);
        assert(CGRectEqualToRect(filter.channelMotion.current,CGRectMake(.2,.2,.4,.4)));
        // A zero-duration channel update also leaves the blur running.
        [filter animateChannelMaskToRect:CGRectMake(0,0,.3,1) duration:0 easing:RedBackdropEasingLinear];
        assert(filter.blurMotion.active && filter.animationTimer==shared);
        filter.blurMotion.start=NSProcessInfo.processInfo.systemUptime-3;[shared fire];
        assert(!filter.animating && !filter.blurMotion.active);
        assert(CGRectEqualToRect(filter.blurMotion.current,CGRectMake(0,0,1,1)));

        // Exercise the other retarget direction and stop both effects together.
        [filter animateChannelMaskToRect:CGRectMake(0,0,1,1) duration:2 easing:RedBackdropEasingLinear];
        NSTimeInterval channelStart=filter.channelMotion.start;
        [filter animateBlurMaskToRect:CGRectZero duration:1 easing:RedBackdropEasingSmooth];
        [filter animateBlurMaskToRect:CGRectMake(.1,.1,.2,.2) duration:1 easing:RedBackdropEasingLinear];
        assert(filter.channelMotion.start==channelStart && filter.channelMotion.active);
        [filter refreshRequested:nil];[filter disable];
        assert(!filter.animating && !filter.refreshTimer && !filter.configuration.enabled && filter.windowCount==0);
        assert(!filter.channelMotion.active && !filter.blurMotion.active);
        [filter shutdown];[filter shutdown];

        RBMask *mask=[RBMask new];
        [mask updateRect:CGRectMake(.2,.2,.6,.6) size:CGSizeMake(1000,800) feather:80];
        assert(CGColorGetAlpha((__bridge CGColorRef)mask.horizontal.colors.firstObject)==0);
        [mask updateRect:CGRectMake(0,0,1,1) size:CGSizeMake(1000,800) feather:80];
        assert(CGColorGetAlpha((__bridge CGColorRef)mask.horizontal.colors.firstObject)==1);
        assert(CGColorGetAlpha((__bridge CGColorRef)mask.horizontal.colors.lastObject)==1);
        [mask updateRect:CGRectZero size:CGSizeMake(1000,800) feather:80];assert(mask.hidden);
        assert(RBEase(.45,RedBackdropEasingSnap)==0 && RBEase(.55,RedBackdropEasingSnap)==1);
        TestBackdrop *retiring=[TestBackdrop new];RedBackdropConfiguration *enabled=[RedBackdropConfiguration new];enabled.enabled=YES;
        [retiring applyConfiguration:enabled];
        TestSurface *retired=(id)retiring.windows.lastObject;
        [retiring retireChannel];
        assert(retiring.windowCount==1 && retiring.channelRetired);
        assert(retired.closed && retired.orderedOut && !retired.backdrop && !retired.contentView.layer.mask);
        [retiring shutdown];assert(retiring.windowCount==0);
        TestBackdrop *sweeping=[TestBackdrop new];[sweeping applyConfiguration:enabled];
        TestSurface *sweepBlur=(id)sweeping.windows[0],*sweepChannel=(id)sweeping.windows[1];
        NSDictionary *frame=@{@"viewportWidth":@1000,@"viewportHeight":@800,@"height":@800,
            @"originX":@1640,@"originY":@400,@"channelRadius":@1140,@"band":@240,
            @"blurFrontRadius":@1140,@"blurRearRadius":@1060,@"settleProgress":@0};
        [sweeping applySweepFrame:frame displayID:@1 greenGain:.6 blueGain:.3 blurRadius:3];
        assert(sweeping.configuration.enabled && sweepBlur.hasSweepFilters && sweepChannel.hasSweepFilters);
        id blurFilter=sweepBlur.backdrop.filters.firstObject,channelFilter=sweepChannel.backdrop.filters.firstObject;
        id blurImage=sweepBlur.sweepMask.contents,channelImage=sweepChannel.sweepMask.contents;
        [sweeping applySweepFrame:frame displayID:@1 greenGain:.7 blueGain:.4 blurRadius:3];
        assert(sweepBlur.backdrop.filters.firstObject==blurFilter);
        assert(sweepChannel.backdrop.filters.firstObject!=channelFilter && sweepChannel.sweepGreen==.7 && sweepChannel.sweepBlue==.4);
        assert(sweepBlur.sweepMask.contents==blurImage && sweepChannel.sweepMask.contents==channelImage);
        [sweeping applySweepFrame:frame displayID:@1 greenGain:.7 blueGain:.4 blurRadius:0];
        assert(sweepBlur.backdrop.filters.count==0);
        [sweeping applySweepFrame:frame displayID:@1 greenGain:.7 blueGain:.4 blurRadius:2];
        assert(sweepBlur.backdrop.filters.count==1 && sweepBlur.sweepBlur==2);
        [sweeping shutdown];assert(!sweeping.sweepFrames.count && !sweeping.windowCount);
        puts("Independent blur/channel masks, feathering, concurrent animation, ordering, and dormant cleanup passed.");
    }
}
