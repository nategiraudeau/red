#import "overlay.h"

@interface RedOverlayWindow : NSWindow
@end
@implementation RedOverlayWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface RedOverlays ()
@property (copy) RedOverlayContentFactory contentFactory;
@property NSMutableArray<NSWindow *> *windows;
@end

@implementation RedOverlays
- (instancetype)init {
    if ((self=[super init])) _windows=[NSMutableArray array];
    return self;
}
- (void)closeWindows {
    for (NSWindow *window in self.windows) [window close];
    [self.windows removeAllObjects];
}
- (void)showWithContentFactory:(RedOverlayContentFactory)factory {
    self.contentFactory=factory;
    [self synchronizeScreens];
}
- (void)synchronizeScreens {
    [self closeWindows];
    if (!self.contentFactory) return;
    for (NSScreen *screen in NSScreen.screens) {
        NSView *content=self.contentFactory(screen);
        if (!content) continue;
        RedOverlayWindow *window=[[RedOverlayWindow alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.releasedWhenClosed=NO;
        window.opaque=NO;
        window.backgroundColor=NSColor.clearColor;
        window.hasShadow=NO;
        window.ignoresMouseEvents=YES;
        window.hidesOnDeactivate=NO;
        window.animationBehavior=NSWindowAnimationBehaviorNone;
        window.level=NSStatusWindowLevel;
        window.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
        content.frame=NSMakeRect(0,0,screen.frame.size.width,screen.frame.size.height);
        content.autoresizingMask=NSViewWidthSizable | NSViewHeightSizable;
        window.contentView=content;
        [self.windows addObject:window];
        [window orderFrontRegardless];
    }
}
- (void)forEachContent:(void (^)(NSView *content))update {
    for (NSWindow *window in self.windows) update(window.contentView);
}
- (void)hide {
    self.contentFactory=nil;
    [self closeWindows];
}
- (void)dealloc {
    for (NSWindow *window in _windows) [window close];
}
@end
