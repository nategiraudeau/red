#import "overlay_webview.h"
#import <math.h>

@interface RedSweepMessageProxy : NSObject <WKScriptMessageHandler>
@property (weak) RedOverlayWebView *owner;
@end

@interface RedOverlayWebView ()
@property NSURL *entryURL;
@property BOOL contentReady;
@property BOOL channelEnabled;
@property BOOL hasPendingState;
@property NSTimeInterval pulseTime;
@property NSString *sweepToken;
@property NSTimer *frameClock;
@property BOOL frameRequestInFlight;
@property NSTimeInterval frameClockDeadline;
@property (copy) void (^frameHandler)(NSDictionary *);
- (void)receiveSweep:(WKScriptMessage *)message;
@end
@implementation RedSweepMessageProxy
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.owner receiveSweep:message];
}
@end

@implementation RedOverlayWebView
- (instancetype)initWithURL:(NSURL *)url {
    WKWebViewConfiguration *configuration=[WKWebViewConfiguration new];
    configuration.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    if ((self=[super initWithFrame:NSZeroRect configuration:configuration])) {
        self.entryURL=url;
        RedSweepMessageProxy *proxy=[RedSweepMessageProxy new];proxy.owner=self;
        [configuration.userContentController addScriptMessageHandler:proxy name:@"redSweep"];
        self.navigationDelegate=self;
        self.underPageBackgroundColor=NSColor.clearColor;
        // macOS WebKit still exposes transparent page backing through KVC only.
        // Keep this compatibility hook isolated from the window/filter controllers.
        [self setValue:@NO forKey:@"drawsBackground"];
        if (url.isFileURL) [self loadFileURL:url allowingReadAccessToURL:url.URLByDeletingLastPathComponent];
        else [self loadRequest:[NSURLRequest requestWithURL:url]];
    }
    return self;
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    decision([action.request.URL isEqual:self.entryURL] && action.targetFrame.isMainFrame ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)stopFrameClock {
    [self.frameClock invalidate];self.frameClock=nil;self.frameRequestInFlight=NO;
}
- (void)startFrameClock:(NSString *)token {
    [self stopFrameClock];
    self.frameClockDeadline=NSProcessInfo.processInfo.systemUptime+4;
    __weak RedOverlayWebView *weakSelf=self;
    NSString *script=[NSString stringWithFormat:@"window.dispatchEvent(new CustomEvent('red:animation-frame',{detail:'%@'}))",token];
    self.frameClock=[NSTimer timerWithTimeInterval:1.0/60 repeats:YES block:^(NSTimer *timer) {
        RedOverlayWebView *owner=weakSelf;
        if(!owner || ![owner.sweepToken isEqual:token]) {[timer invalidate];return;}
        if(NSProcessInfo.processInfo.systemUptime>owner.frameClockDeadline) {[owner stopFrameClock];return;}
        // Background WKWebViews throttle JS timers. Host ticks bypass that
        // throttle; one outstanding evaluation prevents a slow page queuing work.
        if(owner.frameRequestInFlight) return;
        owner.frameRequestInFlight=YES;
        [owner evaluateJavaScript:script completionHandler:^(id value,NSError *error) {
            RedOverlayWebView *current=weakSelf;
            if([current.sweepToken isEqual:token]) {
                current.frameRequestInFlight=NO;
                if(error) [current stopFrameClock];
            }
        }];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.frameClock forMode:NSRunLoopCommonModes];
}
- (void)setChannelEnabled:(BOOL)enabled animate:(BOOL)animate {
    [self stopFrameClock];
    self.sweepToken=nil;self.frameHandler=nil;
    self.channelEnabled=enabled;
    self.hasPendingState=YES;
    self.pulseTime=enabled && animate ? NSProcessInfo.processInfo.systemUptime : 0;
    [self publishChannelState];
}
- (BOOL)animateChannelWithCompletion:(void (^)(void))completion {
    return [self animateChannelAt:NSDate.date.timeIntervalSince1970*1000 frame:nil completion:completion];
}
- (BOOL)readyForSweep {return self.contentReady;}
- (void)receiveSweep:(WKScriptMessage *)message {
    if(!message.frameInfo.isMainFrame || ![message.body isKindOfClass:NSDictionary.class]) return;
    NSDictionary *frame=message.body;
    if(!self.sweepToken || ![frame[@"token"] isEqual:self.sweepToken]) return;
    for(NSString *key in @[@"elapsedMs",@"durationMs",@"viewportWidth",@"viewportHeight",@"height",@"originX",@"originY",@"band",@"radius",@"channelRadius",@"channelProgress",@"blurIntensity",@"blurFrontRadius",@"blurRearRadius",@"totalDurationMs",@"settleProgress"])
        if(![frame[key] isKindOfClass:NSNumber.class] || !isfinite([frame[key] doubleValue])) return;
    if([frame[@"durationMs"] doubleValue]<=0 || [frame[@"durationMs"] doubleValue]>60000 ||
       [frame[@"viewportWidth"] doubleValue]<=0 || [frame[@"viewportHeight"] doubleValue]<=0 ||
       [frame[@"height"] doubleValue]<=0 || [frame[@"band"] doubleValue]<=0) return;
    self.frameClockDeadline=NSProcessInfo.processInfo.systemUptime+fmax(0,([frame[@"totalDurationMs"] doubleValue]-[frame[@"elapsedMs"] doubleValue])/1000)+1;
    if([frame[@"finished"] boolValue]) [self stopFrameClock];
    if(self.frameHandler) self.frameHandler(frame);
}
- (BOOL)animateChannelAt:(double)epochMilliseconds frame:(void (^)(NSDictionary *))frame completion:(void (^)(void))completion {
    if (!self.contentReady) return NO;
    NSString *token=NSUUID.UUID.UUIDString;self.sweepToken=token;self.frameHandler=frame;
    self.channelEnabled=YES;
    self.hasPendingState=NO;self.pulseTime=0;
    [self startFrameClock:token];
    __weak RedOverlayWebView *weakSelf=self;
    [self callAsyncJavaScript:@"return await new Promise(resolve => { window.dispatchEvent(new CustomEvent('red:channel-state', {detail:{enabled:true,animate:true,nativeFrames:true,token,startAt,ready:resolve}})); })"
                   arguments:@{@"token":token,@"startAt":@(epochMilliseconds)} inFrame:nil inContentWorld:WKContentWorld.pageWorld
           completionHandler:^(id value, NSError *error) {
        RedOverlayWebView *owner=weakSelf;
        if([owner.sweepToken isEqual:token]) {[owner stopFrameClock];owner.sweepToken=nil;owner.frameHandler=nil;completion();}
    }];
    return YES;
}
- (void)publishChannelState {
    if (!self.contentReady || !self.hasPendingState) return;
    BOOL animate=self.pulseTime>0 && NSProcessInfo.processInfo.systemUptime-self.pulseTime<1.4;
    NSString *script=[NSString stringWithFormat:@"window.dispatchEvent(new CustomEvent('red:channel-state',{detail:{enabled:%@,animate:%@}}))",self.channelEnabled ? @"true" : @"false",animate ? @"true" : @"false"];
    self.hasPendingState=NO;self.pulseTime=0;
    [self evaluateJavaScript:script completionHandler:nil];
}
- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    [self stopFrameClock];self.contentReady=NO;
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.contentReady=YES;
    [self publishChannelState];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self stopFrameClock];self.contentReady=NO;self.pulseTime=0;[self reload];
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    NSLog(@"Overlay failed to load %@: %@",self.entryURL,error.localizedDescription);
}
- (void)dealloc {[_frameClock invalidate];}

@end
