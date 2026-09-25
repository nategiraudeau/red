// Integration smoke test: briefly displays the real bundled overlay.
#import "../cmd/red/overlay_darwin.m"
#import "../cmd/red/overlay_webview_darwin.m"
#include <assert.h>

// Hold frame evaluations to exercise backpressure and stale completions without
// stalling WebKit or depending on machine-specific timing.
@interface ClockOverlayView : RedOverlayWebView
@property BOOL holdFrameRequests;
@property NSUInteger heldRequests;
@property (copy) void (^heldCompletion)(id,NSError *);
@end
@implementation ClockOverlayView
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id,NSError *))completion {
    if(self.holdFrameRequests && [script containsString:@"red:animation-frame"]) {
        self.heldRequests++;self.heldCompletion=completion;return;
    }
    [super evaluateJavaScript:script completionHandler:completion];
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc==2 || argc==3);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSURL *url=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];
        RedOverlays *overlays=[RedOverlays new];
        [overlays showWithContentFactory:^NSView *(NSScreen *screen) {
            return [[ClockOverlayView alloc] initWithURL:url];
        }];
        assert(overlays.windows.count==NSScreen.screens.count && overlays.windows.count>0);
        for (NSWindow *window in overlays.windows) {
            assert(window.ignoresMouseEvents && !window.canBecomeKeyWindow && !window.opaque);
            RedOverlayWebView *view=(RedOverlayWebView *)window.contentView;
            assert(![[view valueForKey:@"drawsBackground"] boolValue]);
            __block BOOL ready=NO;
            __block NSString *lastError=@"No response from WebKit";
            NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:15];
            while (!ready && deadline.timeIntervalSinceNow>0) {
                [view evaluateJavaScript:@"JSON.stringify({grid:!!document.querySelector('.grid'), background:getComputedStyle(document.body).backgroundColor, ready:document.querySelector('.grid')?.dataset.ready === 'true', blank:(()=>{const c=document.querySelector('canvas.grid');if(!c)return false;const pixels=c.getContext('2d').getImageData(0,0,c.width,c.height).data;return pixels.every((v,i)=>i%4!==3 || v===0);})()})" completionHandler:^(id value, NSError *error) {
                    if (!error && [value isKindOfClass:NSString.class]) {
                        NSDictionary *probe=[NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                        ready=[probe[@"grid"] boolValue] && [probe[@"background"] isEqual:@"rgba(0, 0, 0, 0)"] && [probe[@"ready"] boolValue] && [probe[@"blank"] boolValue];
                    }
                    lastError=error ? error.description : [NSString stringWithFormat:@"DOM probe returned %@; URL=%@",value,view.URL];
                }];
                [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.1]];
            }
            if (!ready) { [overlays hide];fprintf(stderr,"Overlay web content did not load correctly: %s\n",lastError.UTF8String);return 1; }
            if(argc==3) {
                NSString *probe=[NSString stringWithContentsOfFile:[NSString stringWithUTF8String:argv[2]] encoding:NSUTF8StringEncoding error:nil];
                assert(probe);
                __block BOOL checked=NO;__block NSInteger frames=0;
                [view evaluateJavaScript:[probe stringByAppendingString:@";window.checkSweepPixels()"] completionHandler:^(id value,NSError *error) {
                    if(error) fprintf(stderr,"Canvas parity: %s\n",error.description.UTF8String);
                    frames=[value integerValue];checked=YES;
                }];
                NSDate *pixelDeadline=[NSDate dateWithTimeIntervalSinceNow:30];
                while(!checked && pixelDeadline.timeIntervalSinceNow>0) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
                assert(checked && frames==50);
                puts("Canvas: 50 pixel-identical frames across five display scales, including replay and clearing.");
            }
            [view evaluateJavaScript:@"JSON.stringify({width:innerWidth,height:innerHeight,scale:devicePixelRatio,visibility:document.visibilityState})" completionHandler:^(id value,NSError *error) {printf("Web surface: %s\n",[value description].UTF8String);}];
            // Exercise the native-to-web event and ensure the one-shot clears.
            __block BOOL filterReady=NO;
            NSTimeInterval sweepStart=NSProcessInfo.processInfo.systemUptime;
            __block NSTimeInterval filterDelay=0;
            __block NSUInteger packets=0;
            __block BOOL handoff=NO;
            __block double lastElapsed=-1;
            __block NSUInteger repeated=0,longGaps=0;
            __block double largestGap=0;
            assert([view animateChannelAt:NSDate.date.timeIntervalSince1970*1000 frame:^(NSDictionary *frame) {
                double elapsed=[frame[@"elapsedMs"] doubleValue];
                if(lastElapsed>=0) {
                    double gap=elapsed-lastElapsed;largestGap=fmax(largestGap,gap);
                    if(gap>25) longGaps++;
                    if(floor(elapsed*60/1000)==floor(lastElapsed*60/1000)) repeated++;
                }
                lastElapsed=elapsed;
                packets++;handoff=handoff || [frame[@"handoff"] boolValue];
                if ([frame[@"handoff"] boolValue]) assert([frame[@"elapsedMs"] doubleValue]>=100);
            } completion:^{
                filterReady=YES;
                filterDelay=NSProcessInfo.processInfo.systemUptime-sweepStart;
            }]);
            [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.3]];
            __block BOOL effectChecked=NO;
            __block BOOL effectOK=NO;
            __block BOOL reducedMotion=NO;
            [view evaluateJavaScript:@"matchMedia('(prefers-reduced-motion: reduce)').matches" completionHandler:^(id value, NSError *error) { reducedMotion=[value boolValue]; }];
            [view evaluateJavaScript:@"matchMedia('(prefers-reduced-motion: reduce)').matches || document.querySelector('.grid').dataset.effect === 'ripple'" completionHandler:^(id value, NSError *error) {
                effectOK=!error && [value boolValue];effectChecked=YES;
            }];
            NSDate *effectDeadline=[NSDate dateWithTimeIntervalSinceNow:5];
            while (!effectChecked && effectDeadline.timeIntervalSinceNow>0) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
            assert(effectChecked && effectOK);
            [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3.5]];
            effectChecked=NO;effectOK=NO;
            [view evaluateJavaScript:@"document.querySelector('.grid').dataset.effect === 'idle' && (()=>{const c=document.querySelector('.grid');return c.getContext('2d').getImageData(0,0,c.width,c.height).data.every((v,i)=>i%4!==3 || v===0)})()" completionHandler:^(id value, NSError *error) {
                effectOK=!error && [value boolValue];effectChecked=YES;
            }];
            effectDeadline=[NSDate dateWithTimeIntervalSinceNow:5];
            while (!effectChecked && effectDeadline.timeIntervalSinceNow>0) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
            assert(effectChecked && effectOK);
            printf("Web sample pacing: %lu packets, %lu repeated logical frames, %lu gaps >25ms, max gap %.2fms\n",
                (unsigned long)packets,(unsigned long)repeated,(unsigned long)longGaps,largestGap);
            assert(filterReady && filterDelay<3.5);
            assert(!view.frameClock && !view.frameRequestInFlight);
            ClockOverlayView *clockView=(ClockOverlayView *)view;
            clockView.holdFrameRequests=YES;clockView.sweepToken=@"old";
            [clockView startFrameClock:@"old"];
            [clockView.frameClock fire];[clockView.frameClock fire];
            assert(clockView.heldRequests==1 && clockView.frameRequestInFlight);
            void (^oldCompletion)(id,NSError *)=clockView.heldCompletion;
            NSTimer *oldClock=clockView.frameClock;
            clockView.sweepToken=@"new";[clockView startFrameClock:@"new"];
            assert(!oldClock.valid);
            [clockView.frameClock fire];assert(clockView.heldRequests==2);
            oldCompletion(nil,nil);assert(clockView.frameRequestInFlight);
            clockView.heldCompletion(nil,nil);assert(!clockView.frameRequestInFlight);
            [clockView.frameClock fire];assert(clockView.heldRequests==3);
            NSTimer *cancelledClock=clockView.frameClock;
            [clockView setChannelEnabled:NO animate:NO];
            assert(!cancelledClock.valid && !clockView.frameClock && !clockView.frameRequestInFlight);
            clockView.heldCompletion(nil,nil);assert(!clockView.frameClock);
            clockView.sweepToken=@"timeout";[clockView startFrameClock:@"timeout"];
            clockView.frameClockDeadline=0;[clockView.frameClock fire];assert(!clockView.frameClock);
            clockView.sweepToken=nil;clockView.holdFrameRequests=NO;clockView.heldCompletion=nil;
            puts("Native frame clock: backpressure, stale replies, restart, cancellation and timeout passed.");
            assert(reducedMotion || (packets>0 && handoff && filterDelay>=2.5));
        }
        [overlays hide];
        assert(overlays.windows.count==0);
        puts("Overlay WKWebView: bundled TS/SCSS grid loaded, transparent page backing, click-through windows, and cleanup passed.");
    }
    return 0;
}
