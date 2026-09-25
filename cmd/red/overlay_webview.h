#import <WebKit/WebKit.h>

// Dedicated overlay web app host; no access to the editor's settings bridge.
@interface RedOverlayWebView : WKWebView <WKNavigationDelegate>
@property (readonly) BOOL readyForSweep;
- (void)setChannelEnabled:(BOOL)enabled animate:(BOOL)animate;
- (BOOL)animateChannelWithCompletion:(void (^)(void))completion;
- (BOOL)animateChannelAt:(double)epochMilliseconds frame:(void (^)(NSDictionary *frame))frame completion:(void (^)(void))completion;
- (instancetype)initWithURL:(NSURL *)url;
@end
