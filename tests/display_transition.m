// Exercise the actual native animation without reading or changing display colors.
#import "../cmd/red/settings.m"
#import "../cmd/red/channel_filter_darwin.m"
#import "../cmd/red/backdrop_filter_darwin.m"
#import "../cmd/red/overlay_darwin.m"
#import "../cmd/red/overlay_webview_darwin.m"
#import "../cmd/red/sweep_controller_darwin.m"
#import "../cmd/red/bridge_darwin.m"
#include <assert.h>
static double scheduledAmount=0;
@interface TestSettingsStore : RedSettingsStore
@end
@implementation TestSettingsStore
- (NSDictionary *)handleEvent:(NSString *)event payload:(NSDictionary *)payload {
    double amount=scheduledAmount;
    if ([event isEqual:@"preview"]) amount=[payload[@"minute"] doubleValue]/1440;
    return @{@"settings":@{@"paused":@(scheduledAmount==0),@"maximum":@1,@"falloff":@{@"green":@.7,@"blue":@.3},@"shortcut":@{@"label":@"R"}},@"effective":@(amount)};
}
@end

@interface TestDisplays : RedChannelFilter
@property NSMutableArray<NSNumber *> *samples;
@end
@implementation TestDisplays
- (instancetype)init {
    if ((self=[super init])) {self.samples=[NSMutableArray array];self.lastAmount=0;self.dirty=NO;}
    return self;
}
- (void)apply:(double)amount force:(BOOL)force {
    [self.samples addObject:@(amount)];self.lastAmount=amount;self.dirty=NO;
}
@end
@interface TestOverlayEvents : RedOverlays
@property NSUInteger updates;
@end
@implementation TestOverlayEvents
- (void)forEachContent:(void (^)(NSView *))update { self.updates++; }
@end
static void RunFor(double seconds) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow>0) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:end];
}
int main(void) {
    @autoreleasepool {
        RequestStore=[TestSettingsStore new];
        assert(ChannelGain(0,0)==1 && ChannelGain(1,0)==0 && ChannelGain(.01,0)==0);
        assert(ChannelGain(0,1)==1 && ChannelGain(1,1)==0 && ChannelGain(.99,1)==1);
        for (double midpoint=.1;midpoint<.95;midpoint+=.2) {
            assert(ChannelGain(0,midpoint)==1 && ChannelGain(1,midpoint)==0);
            assert(fabs(ChannelGain(midpoint,midpoint)-.5)<1e-12);
        }
        assert(ChannelGain(.4,.3)<ChannelGain(.4,.7));
        assert(TintEaseInOut(0)==0 && TintEaseInOut(1)==1);
        assert(fabs(TintEaseInOut(0.5)-0.5)<0.00001);
        assert(TintEaseInOut(0.25)<0.25 && TintEaseInOut(0.75)>0.75);
        TestDisplays *display=[TestDisplays new];
        // All ordinary target changes finish in 150 ms regardless of intensity.
        [display transitionTo:.1 force:NO];
        assert(fabs(display.transitionDuration-.15)<1e-12);
        display.transitionStart=NSProcessInfo.processInfo.systemUptime-.3;
        [display.transitionTimer fire];
        assert(display.lastAmount==.1 && display.transitionTimer==nil);
        [display restore];
        [display transitionTo:1 force:NO];
        assert(fabs(display.transitionDuration-.15)<1e-12);
        display.transitionStart=NSProcessInfo.processInfo.systemUptime-.075;
        [display.transitionTimer fire];
        assert(display.lastAmount>0 && display.lastAmount<1 && display.transitionTimer);
        display.transitionStart=NSProcessInfo.processInfo.systemUptime-.15;
        [display.transitionTimer fire];
        assert(display.lastAmount==1 && display.transitionTimer==nil);
        [display transitionTo:0 force:NO];
        assert(display.transitionDuration==.15);
        [display restore];
        [display transitionTo:1 force:NO];
        NSTimer *timer=display.transitionTimer;
        [display transitionTo:1 force:YES];
        assert(display.transitionTimer==timer);
        RunFor(0.08);
        assert(display.lastAmount>0 && display.lastAmount<1);
        double visible=display.lastAmount;
        [display transitionTo:0.2 force:NO];
        assert(display.transitionFrom==visible && display.lastAmount==visible);
        RunFor(0.4);
        assert(display.lastAmount==0.2 && display.transitionTimer==nil);
        assert(display.samples.count>3);
        [display transitionTo:0 force:NO];
        RunFor(0.2);
        assert(display.lastAmount==0 && display.transitionTimer==nil);
        [display transitionTo:1 force:NO];
        RunFor(0.04);
        [display restore];
        NSUInteger count=display.samples.count;
        RunFor(0.2);
        assert(display.lastAmount==0 && display.transitionTimer==nil && display.samples.count==count);
        // An unused overlay controller must never allocate screen windows, and
        // its lifecycle must leave the channel transition running independently.
        RedOverlays *overlays=[RedOverlays new];
        [display transitionTo:.3 force:NO];
        NSTimer *independentTimer=display.transitionTimer;
        [overlays synchronizeScreens];[overlays hide];
        assert(overlays.windows.count==0 && overlays.contentFactory==nil);
        assert(display.transitionTimer==independentTimer);
        [display restore];
        RedApp *app=[RedApp new];app.channelFilter=display;app.overlays=overlays;
        [app preview:nil];
        assert(app.previewTimer && fabs(app.previewTimer.timeInterval-1.0/60)<1e-12);
        assert(display.transitionTimer==nil);
        app.previewStart=NSProcessInfo.processInfo.systemUptime-3;
        [app tick:nil];
        NSDictionary *state=[app editorState];
        assert([state[@"preview"] boolValue]);
        assert(fabs([state[@"minute"] doubleValue]-720)<5);
        assert(fabs(display.lastAmount-.5)<.01);
        assert(display.greenMidpoint==.7 && display.blueMidpoint==.3);
        app.previewStart=NSProcessInfo.processInfo.systemUptime-6;
        [app tick:nil];RunFor(.2);
        assert(!app.previewTimer && ![[app editorState][@"preview"] boolValue] && display.lastAmount==0);
        scheduledAmount=.4;
        [app preview:nil];
        app.previewStart=NSProcessInfo.processInfo.systemUptime-4;
        [app tick:nil];
        [app preview:nil];RunFor(.6);
        assert(!app.previewTimer && display.lastAmount==.4);
        TestOverlayEvents *events=[TestOverlayEvents new];app.overlays=events;
        scheduledAmount=0;[app tick:nil];
        events.updates=0;
        scheduledAmount=.4;[app tick:nil];
        assert(events.updates==1);
        [app tick:nil];assert(events.updates==1);
        [app preview:nil];[app tick:nil];
        assert(events.updates==1);
        [app preview:nil];
        scheduledAmount=0;[app tick:nil];
        assert(events.updates==2);
        [display restore];
        // The production bridge now calls the real native store directly.
        NSString *directory=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *path=[directory stringByAppendingPathComponent:@"settings.json"];
        RequestStore=[[RedSettingsStore alloc] initWithPath:path];
        NSMutableDictionary *nativeSettings=[RedDefaultSettings() mutableCopy];
        nativeSettings[@"points"]=@[@{@"minute":@0,@"intensity":@.4}];
        assert([RequestStore commit:nativeSettings error:NULL]);
        [app tick:nil];assert([app.settings[@"paused"] boolValue]);
        [app toggle:nil];RunFor(.2);
        assert(!app.actionError.length && ![app.settings[@"paused"] boolValue]);
        assert(fabs(display.lastAmount-.4)<1e-10);
        nativeSettings=[app.settings mutableCopy];nativeSettings[@"maximum"]=@.5;
        [app commitSettings:nativeSettings];RunFor(.2);assert(fabs(display.lastAmount-.2)<1e-10);
        assert([[[[RedSettingsStore alloc] initWithPath:path] settings][@"maximum"] doubleValue]==.5);
        [app toggle:nil];RunFor(.2);assert(display.lastAmount==0);
        assert([NSFileManager.defaultManager removeItemAtPath:directory error:NULL]);
        puts("Six-second preview: curve sampling, synchronized playhead, paused playback, completion and cancellation passed.");
        puts("Native tint transitions: easing, retargeting, completion, and immediate restoration passed.");
    }
}
