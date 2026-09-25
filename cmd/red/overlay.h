#import <Cocoa/Cocoa.h>

// Called once per screen when showing/rebuilding overlays. Return a fresh view.
typedef NSView * (^RedOverlayContentFactory)(NSScreen *screen);

// Main-thread, click-through desktop surfaces. Owns windows only; never reads or
// changes gamma tables. No windows are created until showWithContentFactory:.
@interface RedOverlays : NSObject
- (void)showWithContentFactory:(RedOverlayContentFactory)factory;
- (void)synchronizeScreens;
- (void)forEachContent:(void (^)(NSView *content))update;
- (void)hide;
@end
