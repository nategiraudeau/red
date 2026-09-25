#import <Cocoa/Cocoa.h>
#import "channel_filter.h"
#import "backdrop_filter.h"
#import "overlay_webview.h"

@interface RedSweepController : NSObject
@property (readonly) BOOL active;
- (instancetype)initWithChannel:(RedChannelFilter *)channel backdrop:(RedBackdropFilter *)backdrop;
- (void)setTargetIntensity:(double)intensity greenMidpoint:(double)green blueMidpoint:(double)blue;
- (BOOL)beginWithViews:(NSArray<RedOverlayWebView *> *)views;
- (void)cancel;
// Finish immediately when a screen/wake event replaces the web surfaces.
- (void)finish;
@end
