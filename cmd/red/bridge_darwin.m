#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <Carbon/Carbon.h>
#import <CoreGraphics/CoreGraphics.h>
#import "bridge.h"
#import "channel_filter.h"
#import "backdrop_filter.h"
#import "sweep_controller.h"
#import "overlay.h"
#import "overlay_webview.h"
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreImage/CoreImage.h>

static RedSettingsStore *RequestStore;
static NSDictionary *Request(NSString *event, NSDictionary *payload) {
    return [RequestStore handleEvent:event payload:payload];
}

static NSTextField *Label(NSString *text, NSRect rect, CGFloat size) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.frame = rect;
    label.font = [NSFont systemFontOfSize:size];
    return label;
}
// Generated from frontend/src/icons.tsx; AppKit templates adapt to the menu bar.
static NSImage *RedIcon(NSString *name, NSString *label) {
    static NSMutableDictionary<NSString *, NSImage *> *images;
    if (!images) images=[NSMutableDictionary new];
    NSImage *image=images[name];
    if (!image) {
        NSString *path=[NSBundle.mainBundle pathForResource:name ofType:@"svg" inDirectory:@"Icons"];
        image=[[NSImage alloc] initWithContentsOfFile:path];
        image.size=NSMakeSize(18,18);
        image.template=YES;
        if (image) images[name]=image;
    }
    image.accessibilityDescription=label;
    return image;
}

// Keep native keyboard/accessibility behavior, but give icon-only controls a
// consistent visible surface instead of the tiny textured toolbar bezel.
@interface RedIconButton : NSButton
@property NSTrackingArea *hoverArea;
@property BOOL hovered;
@property BOOL ghost;
@property BOOL grouped;
@property BOOL roundedLeft;
@property BOOL roundedRight;
@property (nonatomic) BOOL selectedBorder;
@property CALayer *borderGlimmer;
@property (nonatomic) CGFloat interactionLevel;
@property BOOL animatesIconChanges;
@property NSImage *outgoingIcon;
@property (nonatomic) CGFloat iconProgress;
- (void)animateInteraction;
@end
@interface RedIconButtonCell : NSButtonCell
@end
@implementation RedIconButtonCell
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [(RedIconButton *)self.controlView animateInteraction];
}
@end
@implementation RedIconButton
+ (Class)cellClass { return RedIconButtonCell.class; }
+ (id)defaultAnimationForKey:(NSString *)key {
    if ([key isEqualToString:@"interactionLevel"] || [key isEqualToString:@"iconProgress"]) return [CABasicAnimation animation];
    return [super defaultAnimationForKey:key];
}
- (void)setIconProgress:(CGFloat)iconProgress {
    _iconProgress=iconProgress;
    if (iconProgress>=1) self.outgoingIcon=nil;
    [self setNeedsDisplay:YES];
}
- (void)setImage:(NSImage *)image {
    NSImage *previous=self.image;
    [super setImage:image];
    if (!self.animatesIconChanges || previous==image || !previous) return;
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || !self.window.visible) {
        self.iconProgress=1;
        return;
    }
    self.outgoingIcon=previous;
    self.iconProgress=0;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration=0.45;
        context.timingFunction=[CAMediaTimingFunction functionWithControlPoints:0.65 :0 :0.35 :1];
        ((RedIconButton *)self.animator).iconProgress=1;
    } completionHandler:nil];
}
- (void)drawIcon:(NSImage *)source inRect:(NSRect)rect ink:(NSColor *)ink opacity:(CGFloat)opacity blur:(CGFloat)blur {
    if (opacity<=0) return;
    NSImage *image=[source copy];
    [image lockFocus];
    [ink setFill];
    NSRectFillUsingOperation(NSMakeRect(0,0,image.size.width,image.size.height),NSCompositingOperationSourceIn);
    [image unlockFocus];
    image.template=NO;
    if (blur>0.01) {
        // Render at backing resolution, with room for the Gaussian blur's tail.
        CGFloat scale=self.window.backingScaleFactor ?: 1;
        NSRect proposed=NSMakeRect(0,0,rect.size.width*scale,rect.size.height*scale);
        NSImage *raster=[[NSImage alloc] initWithSize:proposed.size];
        [raster lockFocus];
        [image drawInRect:proposed];
        [raster unlockFocus];
        CGImageRef bitmap=[raster CGImageForProposedRect:NULL context:nil hints:nil];
        CIImage *input=[CIImage imageWithCGImage:bitmap];
        CGFloat pixelsPerPoint=CGImageGetWidth(bitmap)/rect.size.width;
        CIImage *blurred=[input imageByApplyingFilter:@"CIGaussianBlur" withInputParameters:@{kCIInputRadiusKey:@(blur*pixelsPerPoint)}];
        static CIContext *context;
        if (!context) context=[CIContext contextWithOptions:nil];
        CGFloat padding=12;
        CGImageRef output=[context createCGImage:blurred fromRect:CGRectInset(input.extent,-padding*pixelsPerPoint,-padding*pixelsPerPoint)];
        if (output) {
            image=[[NSImage alloc] initWithCGImage:output size:NSInsetRect(rect,-padding,-padding).size];
            CGImageRelease(output);
            rect=NSInsetRect(rect,-padding,-padding);
        }
    }
    [image drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:opacity respectFlipped:YES hints:nil];
}
- (void)setInteractionLevel:(CGFloat)interactionLevel {
    _interactionLevel=interactionLevel;
    [self setNeedsDisplay:YES];
}
- (void)animateInteraction {
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration=0.1;
        context.timingFunction=[CAMediaTimingFunction functionWithControlPoints:0.25 :0.1 :0.25 :1];
        ((RedIconButton *)self.animator).interactionLevel=self.highlighted ? 2 : (self.hovered ? 1 : 0);
    } completionHandler:nil];
}
- (void)setSelectedBorder:(BOOL)selectedBorder {
    if (_selectedBorder==selectedBorder) return;
    _selectedBorder=selectedBorder;
    if (!selectedBorder && self.borderGlimmer) {
        CALayer *outgoing=self.borderGlimmer;
        float opacity=outgoing.presentationLayer ? outgoing.presentationLayer.opacity : outgoing.opacity;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        outgoing.opacity=0;
        [CATransaction commit];
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@(opacity);
        fade.toValue=@0;
        fade.duration=0.2;
        [outgoing addAnimation:fade forKey:@"glow-arrive"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [outgoing removeFromSuperlayer];
            if (self.borderGlimmer==outgoing) self.borderGlimmer=nil;
        });
        [self setNeedsDisplay:YES];
        return;
    }
    [self.borderGlimmer removeFromSuperlayer];
    self.borderGlimmer=nil;
    if (selectedBorder) {
        self.wantsLayer=YES;
        self.layer.masksToBounds=NO;
        CALayer *lights=[CALayer layer];
        lights.frame=self.bounds;
        [self.layer addSublayer:lights];
        self.borderGlimmer=lights;
        BOOL animate=!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        CAShapeLayer *border=[CAShapeLayer layer];
        border.frame=lights.bounds;
        CGPathRef borderPath=CGPathCreateWithRoundedRect(CGRectInset(border.bounds,2,2),6,6,NULL);
        border.path=borderPath;
        CGPathRelease(borderPath);
        border.fillColor=nil;
        NSColor *red=[NSColor colorWithSRGBRed:247.0/255 green:22.0/255 blue:60.0/255 alpha:1];
        border.strokeColor=red.CGColor;
        border.lineWidth=2;
        border.shadowColor=red.CGColor;
        border.shadowOpacity=0.7;
        border.shadowRadius=6;
        border.shadowOffset=CGSizeZero;
        [lights addSublayer:border];
        CABasicAnimation *grow=[CABasicAnimation animationWithKeyPath:@"lineWidth"];
        grow.fromValue=@0.1;
        grow.toValue=@2;
        grow.duration=0.2;
        grow.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        if (animate) {
            [border addAnimation:grow forKey:@"border-arrive"];
            CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue=@0;
            fade.toValue=@1;
            fade.duration=0.2;
            fade.timingFunction=grow.timingFunction;
            [lights addAnimation:fade forKey:@"glow-arrive"];
        }
        for (NSInteger index=0;index<2;index++) {
            BOOL echo=index==1;
            NSColor *tint=echo ? [NSColor colorWithSRGBRed:1 green:0.21 blue:0.35 alpha:1] : NSColor.whiteColor;
            CALayer *halo=[CALayer layer];
            halo.frame=lights.bounds;
            halo.shadowColor=tint.CGColor;
            halo.shadowOpacity=echo ? 0.95 : 0.85;
            halo.shadowRadius=echo ? 10 : 4;
            halo.shadowOffset=CGSizeZero;
            CALayer *ring=[CALayer layer];
            ring.frame=halo.bounds;
            CAShapeLayer *mask=[CAShapeLayer layer];
            mask.frame=ring.bounds;
            CGPathRef path=CGPathCreateWithRoundedRect(CGRectInset(ring.bounds,2,2),6,6,NULL);
            mask.path=path;
            CGPathRelease(path);
            mask.fillColor=nil;
            mask.strokeColor=NSColor.whiteColor.CGColor;
            mask.lineWidth=2;
            ring.mask=mask;
            if (animate) [mask addAnimation:grow forKey:@"ring-arrive"];
            CALayer *orbitLayer=[CALayer layer];
            orbitLayer.frame=CGRectInset(ring.bounds,-ring.bounds.size.width/2,-ring.bounds.size.height/2);
            CALayer *startup=[CALayer layer];
            startup.frame=orbitLayer.bounds;
            CAGradientLayer *light=[CAGradientLayer layer];
            light.frame=startup.bounds;
            light.type=kCAGradientLayerConic;
            light.startPoint=CGPointMake(0.5,0.5);
            light.endPoint=CGPointMake(0.5,1);
            NSMutableArray *colors=[NSMutableArray array];
            for (NSNumber *alpha in @[@0,@0.03,@0.19,@0.5,@0.8,@0.5,@0.19,@0.03,@0,@0])
                [colors addObject:(id)[tint colorWithAlphaComponent:MIN(1,alpha.doubleValue*(echo ? 1.125 : 1))].CGColor];
            light.colors=colors;
            light.locations=echo ? @[@0,@0.02,@0.04,@0.10,@0.17,@0.27,@0.36,@0.41,@0.44,@1] : @[@0,@0.03,@0.07,@0.12,@0.17,@0.22,@0.27,@0.31,@0.34,@1];
            [startup addSublayer:light];
            [orbitLayer addSublayer:startup];
            [ring addSublayer:orbitLayer];
            [halo addSublayer:ring];
            [lights addSublayer:halo];
            // Randomized offset remains bounded around the opposite side, with no phase runaway.
            double offset=-(155+arc4random_uniform(5001)/100.0)*M_PI/180;
            if (echo) light.transform=CATransform3DMakeRotation(offset,0,0,1);
            if (animate) {
                CABasicAnimation *orbit=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                orbit.fromValue=@0;
                orbit.toValue=@(-2*M_PI);
                orbit.duration=4.5;
                orbit.repeatCount=HUGE_VALF;
                orbit.timingFunction=echo ? [CAMediaTimingFunction functionWithControlPoints:0.73 :0.035 :0.27 :0.965] : [CAMediaTimingFunction functionWithControlPoints:0.76 :0.02 :0.24 :0.98];
                [orbitLayer addAnimation:orbit forKey:@"border-glimmer"];
                // Extra whole turns slow to zero without interrupting the repeating base orbit.
                CABasicAnimation *boost=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                boost.fromValue=@0;
                boost.toValue=@(-4*M_PI);
                boost.duration=1.6;
                boost.timingFunction=[CAMediaTimingFunction functionWithControlPoints:0.12 :0.8 :0.2 :1];
                [startup addAnimation:boost forKey:@"startup-spin"];
                if (echo) {
                    CABasicAnimation *drift=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                    drift.fromValue=@(offset-12*M_PI/180);
                    drift.toValue=@(offset+12*M_PI/180);
                    drift.duration=10+arc4random_uniform(4001)/1000.0;
                    drift.autoreverses=YES;
                    drift.repeatCount=HUGE_VALF;
                    drift.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
                    [light addAnimation:drift forKey:@"echo-drift"];
                }
            }
        }
    }
    [self setNeedsDisplay:YES];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea=[[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
}
- (void)mouseEntered:(NSEvent *)event { self.hovered=YES;[self animateInteraction]; }
- (void)mouseExited:(NSEvent *)event { self.hovered=NO;[self animateInteraction]; }
- (void)drawRect:(NSRect)dirtyRect {
    CGFloat inset=self.selectedBorder ? 2 : 1;
    CGFloat radius=self.ghost ? MIN(self.bounds.size.width,self.bounds.size.height)/2 : 6;
    NSBezierPath *surface=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,inset,inset) xRadius:radius yRadius:radius];
    if (self.grouped) {
        NSRect rect=NSInsetRect(self.bounds,inset,inset);
        CGFloat left=self.roundedLeft ? rect.size.height/2 : 4;
        CGFloat right=self.roundedRight ? rect.size.height/2 : 4;
        CGFloat minX=NSMinX(rect),maxX=NSMaxX(rect),minY=NSMinY(rect),maxY=NSMaxY(rect);
        surface=[NSBezierPath bezierPath];
        [surface moveToPoint:NSMakePoint(NSMidX(rect),minY)];
        [surface appendBezierPathWithArcFromPoint:NSMakePoint(maxX,minY) toPoint:NSMakePoint(maxX,maxY) radius:right];
        [surface appendBezierPathWithArcFromPoint:NSMakePoint(maxX,maxY) toPoint:NSMakePoint(minX,maxY) radius:right];
        [surface appendBezierPathWithArcFromPoint:NSMakePoint(minX,maxY) toPoint:NSMakePoint(minX,minY) radius:left];
        [surface appendBezierPathWithArcFromPoint:NSMakePoint(minX,minY) toPoint:NSMakePoint(maxX,minY) radius:left];
        [surface closePath];
    }
    NSColor *fill=self.ghost ? [NSColor.labelColor colorWithAlphaComponent:0.08*self.interactionLevel] : [NSColor.controlBackgroundColor blendedColorWithFraction:0.08*self.interactionLevel ofColor:NSColor.labelColor];
    [fill setFill];[surface fill];
    // The selected border lives in animated layers; disabling restores this stroke immediately.
    if (!self.selectedBorder && !self.ghost) {
        [NSColor.separatorColor setStroke];
        surface.lineWidth=1;
        [surface stroke];
    }
    // Lay out the icon and title as a centered group. Borderless NSButtonCell
    // otherwise stretches the image/title layout to the edges of our surface.
    BOOL hasTitle=self.imagePosition!=NSImageOnly && self.title.length>0;
    BOOL hasImage=self.imagePosition!=NSNoImage && self.image!=nil;
    CGFloat padding=hasTitle ? 12 : (self.ghost ? 5 : 6);
    NSRect content=NSInsetRect(self.bounds,padding,self.ghost ? 5 : 6);
    CGFloat iconWidth=hasImage ? (self.ghost ? 14 : 18) : 0;
    CGFloat gap=hasImage && hasTitle ? 8 : 0;
    NSColor *ink=self.enabled ? (self.contentTintColor ?: NSColor.labelColor) : NSColor.disabledControlTextColor;
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.lineBreakMode=NSLineBreakByTruncatingTail;
    NSDictionary *attributes=@{NSFontAttributeName:self.font ?: [NSFont systemFontOfSize:13],NSForegroundColorAttributeName:ink,NSParagraphStyleAttributeName:paragraph};
    NSSize textSize=hasTitle ? [self.title sizeWithAttributes:attributes] : NSZeroSize;
    CGFloat textWidth=MIN(ceil(textSize.width),MAX(0,content.size.width-iconWidth-gap));
    CGFloat x=NSMidX(content)-(iconWidth+gap+textWidth)/2;
    // Match the frontend's slight optical offset away from the rounded end.
    if (self.grouped) x+=(self.roundedLeft ? 1 : 0)-(self.roundedRight ? 1 : 0);
    if (hasImage) {
        NSSize size=self.image.size;
        CGFloat scale=MIN(iconWidth/MAX(size.width,1),content.size.height/MAX(size.height,1));
        NSRect rect=NSMakeRect(x+(iconWidth-size.width*scale)/2,NSMidY(content)-size.height*scale/2,size.width*scale,size.height*scale);
        if (self.outgoingIcon) {
            CGFloat progress=self.iconProgress;
            CGFloat up=self.isFlipped ? -1 : 1;
            [self drawIcon:self.outgoingIcon inRect:NSOffsetRect(rect,0,up*6*progress) ink:ink opacity:1-progress blur:4*progress];
            [self drawIcon:self.image inRect:NSOffsetRect(rect,0,-up*6*(1-progress)) ink:ink opacity:progress blur:4*(1-progress)];
        } else {
            [self drawIcon:self.image inRect:rect ink:ink opacity:1 blur:0];
        }
    }
    if (hasTitle) {
        NSRect rect=NSMakeRect(x+iconWidth+gap,NSMidY(content)-ceil(textSize.height)/2,textWidth,ceil(textSize.height));
        [self.title drawInRect:rect withAttributes:attributes];
    }
    if (self.window.firstResponder==self && self.window.isKeyWindow) {
        [NSGraphicsContext saveGraphicsState];NSSetFocusRingStyle(NSFocusRingOnly);[surface fill];[NSGraphicsContext restoreGraphicsState];
    }
}
@end

static void SetIcon(NSButton *button, NSString *symbol, NSString *label) {
    button.title=@"";
    button.image=RedIcon(symbol,label);
    button.contentTintColor=NSColor.labelColor;
    button.imagePosition=NSImageOnly;
    button.toolTip=label;
    button.accessibilityLabel=label;
}
static NSButton *IconButton(NSString *symbol, NSString *label, NSRect rect, id target, SEL action) {
    NSButton *button=[RedIconButton buttonWithTitle:@"" target:target action:action];
    button.frame=rect;
    button.bordered=NO;
    button.imageScaling=NSImageScaleNone;
    SetIcon(button,symbol,label);
    return button;
}
// WebKit may cache a dynamic NSColor for rubber-band overscroll. Supply a
// concrete canvas color whenever the window's effective appearance changes.
@interface RedEditorWebView : WKWebView
@end
@implementation RedEditorWebView
- (void)updateCanvasBackground {
    BOOL dark=[[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
    self.underPageBackgroundColor=dark
        ? [NSColor colorWithSRGBRed:32.0/255 green:33.0/255 blue:36.0/255 alpha:1]
        : [NSColor colorWithSRGBRed:250.0/255 green:250.0/255 blue:251.0/255 alpha:1];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self updateCanvasBackground];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateCanvasBackground];
}
@end

@interface RedWindow : NSWindow
@end
@implementation RedWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface RedApp : NSObject <NSApplicationDelegate,NSWindowDelegate,NSPopoverDelegate,WKScriptMessageHandlerWithReply,WKNavigationDelegate>
@property NSStatusItem *status;
@property NSPopover *popover;
@property id outsideMouseMonitor;
@property id insideMouseMonitor;
@property (weak) NSView *popoverAnchor;
@property NSTextField *maximumLabel;
@property NSButton *warningButton;
@property NSString *lastError;
@property NSButton *toggleButton;
@property NSButton *previewButton;
@property NSSlider *maximumSlider;
@property RedChannelFilter *channelFilter;
@property RedBackdropFilter *backdropFilter;
@property RedSweepController *sweepController;
@property RedOverlays *overlays;
@property NSMutableDictionary *settings;
@property NSDictionary *snapshot;
@property RedWindow *window;
@property WKWebView *webView;
@property BOOL editorReady;
@property NSString *lastEditorJSON;
@property NSString *editorMessage;
@property NSString *shortcutText;
@property NSButton *shortcutButton;
@property id keyMonitor;
@property BOOL recording;
@property BOOL hotkeyDown;
@property EventHotKeyRef hotkey;
@property EventHandlerRef hotkeyHandler;
@property NSString *hotkeyError;
@property NSString *actionError;
@property NSTimer *timer;
@property NSTimeInterval previewStart;
@property double previewMinute;
@property NSTimer *previewTimer;
@property BOOL terminating;
@property BOOL showSettingsAtLaunch;
- (void)refresh:(NSDictionary *)snapshot force:(BOOL)force;
- (void)toggle:(id)sender;
- (void)openEditor:(id)sender;
- (void)commitSettings:(NSMutableDictionary *)settings;
- (void)publishEditor;
- (NSDictionary *)editorState;
@end

static __weak RedApp *CurrentApp;
static OSStatus HotKeyHandler(EventHandlerCallRef next, EventRef event, void *context) {
    RedApp *app=CurrentApp;
    if (GetEventKind(event)==kEventHotKeyReleased) { app.hotkeyDown=NO; return noErr; }
    if (!app.hotkeyDown && !app.recording) { app.hotkeyDown=YES; [app toggle:nil]; }
    return noErr;
}
static void DisplayChanged(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *context) {
    if (flags & kCGDisplayBeginConfigurationFlag) return;
    dispatch_async(dispatch_get_main_queue(), ^{ CurrentApp.channelFilter.dirty=YES; });
}
static UInt32 CarbonModifiers(int flags) {
    UInt32 result=0;
    if (flags&1) result|=cmdKey;
    if (flags&2) result|=optionKey;
    if (flags&4) result|=controlKey;
    if (flags&8) result|=shiftKey;
    return result;
}
static NSString *ShortcutConflict(NSDictionary *shortcut) {
    CFArrayRef array=NULL;
    OSStatus err=CopySymbolicHotKeys(&array);
    if (err!=noErr) return @"Cannot check system shortcuts. Try recording the shortcut again.";
    NSArray *keys=CFBridgingRelease(array);
    UInt32 code=[shortcut[@"keyCode"] unsignedIntValue],mods=CarbonModifiers([shortcut[@"modifiers"] intValue]);
    for (NSDictionary *key in keys) {
        if ([key[(__bridge NSString *)kHISymbolicHotKeyEnabled] boolValue] &&
            [key[(__bridge NSString *)kHISymbolicHotKeyCode] unsignedIntValue]==code &&
            [key[(__bridge NSString *)kHISymbolicHotKeyModifiers] unsignedIntValue]==mods) return @"That shortcut is reserved in macOS Keyboard settings. Choose another.";
    }
    return nil;
}

@implementation RedApp
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    CurrentApp=self;
    self.channelFilter=[RedChannelFilter new];self.overlays=[RedOverlays new];self.hotkeyError=@"";self.actionError=@"";
    // Temporary compositor effects are enabled only during the resume sweep.
    self.backdropFilter=[RedBackdropFilter new];
    self.sweepController=[[RedSweepController alloc] initWithChannel:self.channelFilter backdrop:self.backdropFilter];
    // Overlay content is independent of the channel schedule and paused state.
    NSURL *overlayURL=[[NSBundle mainBundle] URLForResource:@"index" withExtension:@"html" subdirectory:@"Overlay"];
    NSString *devURL=NSProcessInfo.processInfo.environment[@"RED_OVERLAY_DEV_URL"];
    if (devURL.length) {
        NSURL *candidate=[NSURL URLWithString:devURL];
        if ([candidate.scheme isEqual:@"http"] && [@[@"localhost",@"127.0.0.1",@"::1"] containsObject:candidate.host]) overlayURL=candidate;
        else NSLog(@"Ignoring RED_OVERLAY_DEV_URL: expected a loopback HTTP URL.");
    }
    if (overlayURL) [self.overlays showWithContentFactory:^NSView *(NSScreen *screen) {
        return [[RedOverlayWebView alloc] initWithURL:overlayURL];
    }];
    else NSLog(@"Overlay assets are missing. Rebuild Red with make build.");
    self.snapshot=Request(@"tick",@{ @"timezone":[NSTimeZone localTimeZone].name });
    self.settings=[self.snapshot[@"settings"] mutableCopy];
    self.status=[[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
    self.status.button.image=RedIcon(@"red-sunset",@"Red screen filter");
    self.status.button.target=self;self.status.button.action=@selector(showPopover:);
    self.status.button.toolTip=@"Red";
    self.popover=[NSPopover new];self.popover.behavior=NSPopoverBehaviorTransient;self.popover.delegate=self;self.popover.animates=NO;
    NSViewController *controller=[NSViewController new];
    controller.view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,248,88)];
    self.popover.contentViewController=controller;
    NSView *view=controller.view;
    self.toggleButton=IconButton(@"red-sunset",@"Resume",NSMakeRect(10,48,30,30),self,@selector(toggle:));[view addSubview:self.toggleButton];
    self.maximumSlider=[NSSlider sliderWithValue:1 minValue:0 maxValue:1 target:self action:@selector(maximumChanged:)];
    self.maximumSlider.frame=NSMakeRect(48,51,146,24);self.maximumSlider.continuous=NO;
    self.maximumSlider.accessibilityLabel=@"Intensity";self.maximumSlider.toolTip=@"Intensity";[view addSubview:self.maximumSlider];
    self.maximumLabel=Label(@"100%",NSMakeRect(196,53,42,20),13);self.maximumLabel.alignment=NSTextAlignmentRight;[view addSubview:self.maximumLabel];
    RedIconButton *curveButton=(RedIconButton *)IconButton(@"curve",@"Edit curve",NSMakeRect(10,10,30,30),self,@selector(openEditor:));
    curveButton.grouped=YES;
    curveButton.roundedLeft=YES;
    [view addSubview:curveButton];
    self.previewButton=IconButton(@"eye",@"Preview day",NSMakeRect(44,10,30,30),self,@selector(preview:));[view addSubview:self.previewButton];
    ((RedIconButton *)self.previewButton).animatesIconChanges=YES;
    ((RedIconButton *)self.previewButton).grouped=YES;
    self.shortcutButton=IconButton(@"keyboard",@"Shortcut",NSMakeRect(78,10,122,30),self,@selector(openShortcut:));self.shortcutButton.font=[NSFont systemFontOfSize:12 weight:NSFontWeightMedium];[view addSubview:self.shortcutButton];
    ((RedIconButton *)self.shortcutButton).grouped=YES;
    ((RedIconButton *)self.shortcutButton).roundedRight=YES;
    self.warningButton=IconButton(@"warning",@"Details",NSMakeRect(208,48,30,30),self,@selector(showError:));self.warningButton.hidden=YES;[view addSubview:self.warningButton];
    RedIconButton *quitButton=(RedIconButton *)IconButton(@"close",@"Quit",NSMakeRect(211,13,24,24),self,@selector(quit:));
    quitButton.ghost=YES;
    quitButton.contentTintColor=NSColor.secondaryLabelColor;
    [view addSubview:quitButton];
    EventTypeSpec types[]={{kEventClassKeyboard,kEventHotKeyPressed},{kEventClassKeyboard,kEventHotKeyReleased}};
    InstallEventHandler(GetEventDispatcherTarget(),HotKeyHandler,2,types,NULL,&_hotkeyHandler);
    [self registerShortcut:self.settings[@"shortcut"]];
    CGDisplayRegisterReconfigurationCallback(DisplayChanged,NULL);
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(woke:) name:NSWorkspaceDidWakeNotification object:nil];
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(woke:) name:NSWorkspaceScreensDidWakeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(woke:) name:NSSystemTimeZoneDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(screensChanged:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dismissPopover:) name:NSApplicationDidResignActiveNotification object:NSApp];
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(dismissPopover:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    self.timer=[NSTimer timerWithTimeInterval:1 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    [self refresh:self.snapshot force:YES];
    if (self.showSettingsAtLaunch) [self openEditor:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    [self openEditor:nil]; return YES;
}
- (BOOL)registerShortcut:(NSDictionary *)shortcut {
    NSString *conflict=ShortcutConflict(shortcut);
    if (conflict) {self.hotkeyError=conflict;return NO;}
    EventHotKeyRef candidate=NULL;
    EventHotKeyID identifier={'RedF',1};
    OSStatus err=RegisterEventHotKey([shortcut[@"keyCode"] unsignedIntValue],CarbonModifiers([shortcut[@"modifiers"] intValue]),identifier,GetEventDispatcherTarget(),kEventHotKeyExclusive,&candidate);
    if (err!=noErr) {self.hotkeyError=[NSString stringWithFormat:@"Shortcut unavailable (%d). Choose another shortcut.",(int)err];return NO;}
    if (self.hotkey) UnregisterEventHotKey(self.hotkey);
    self.hotkey=candidate;self.hotkeyError=@"";self.hotkeyDown=NO;
    return YES;
}
- (void)showPopover:(id)sender {
    if (self.popover.shown) { [self.popover close]; return; }
    self.popoverAnchor=[sender isKindOfClass:NSView.class] ? sender : self.status.button;
    [NSApp activateIgnoringOtherApps:YES];
    [self.popover showRelativeToRect:self.popoverAnchor.bounds ofView:self.popoverAnchor preferredEdge:self.popoverAnchor==self.status.button ? NSRectEdgeMinY : NSRectEdgeMaxY];
    [self.popover.contentViewController.view.window makeKeyWindow];
}
- (void)dismissPopover:(id)sender { [self.popover close]; }
- (void)removePopoverMonitors {
    if (self.outsideMouseMonitor) [NSEvent removeMonitor:self.outsideMouseMonitor];
    if (self.insideMouseMonitor) [NSEvent removeMonitor:self.insideMouseMonitor];
    self.outsideMouseMonitor=nil;self.insideMouseMonitor=nil;
}
- (void)popoverDidShow:(NSNotification *)notification {
    [self removePopoverMonitors];
    __weak RedApp *weakSelf=self;
    NSEventMask clicks=NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown|NSEventMaskOtherMouseDown;
    // Mouse-only global monitoring needs no keyboard/input-monitoring permission.
    // A local monitor also covers clicks in the editor, which the global one cannot see.
    self.outsideMouseMonitor=[NSEvent addGlobalMonitorForEventsMatchingMask:clicks handler:^(NSEvent *event) {
        [weakSelf dismissPopover:nil];
    }];
    self.insideMouseMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:clicks|NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        RedApp *app=weakSelf;
        if (!app.popover.shown) return event;
        if (event.type==NSEventTypeKeyDown) {
            if (event.type==NSEventTypeKeyDown && event.keyCode==kVK_Escape) { [app dismissPopover:nil];return nil; }
            return event;
        }
        if (event.window==app.popover.contentViewController.view.window) return event;
        // Let the anchor's action toggle the popover; don't close then reopen it.
        NSView *anchor=app.popoverAnchor;
        if (anchor && event.window==anchor.window && NSPointInRect([anchor convertPoint:event.locationInWindow fromView:nil],anchor.bounds)) return event;
        [app dismissPopover:nil];
        return event; // The original outside click must still reach its target.
    }];
}
- (void)popoverDidClose:(NSNotification *)notification {
    [self removePopoverMonitors];self.popoverAnchor=nil;
}
- (void)screensChanged:(NSNotification *)notification {
    [self.sweepController finish];
    self.channelFilter.dirty=YES;
    [self.overlays synchronizeScreens];
}
- (void)woke:(NSNotification *)notification {
    [self.sweepController finish];
    [NSTimeZone resetSystemTimeZone];
    self.channelFilter.dirty=YES;
    [self.overlays synchronizeScreens];
    [self tick:nil];
}
- (void)tick:(id)sender {
    @autoreleasepool {
        if (self.terminating) return;
        [self refresh:Request(@"tick",@{ @"timezone":[NSTimeZone localTimeZone].name }) force:NO];
    }
}
- (void)refresh:(NSDictionary *)snapshot force:(BOOL)force {
    BOOL preview=self.previewTimer!=nil;
    if (preview) {
        double elapsed=NSProcessInfo.processInfo.systemUptime-self.previewStart;
        if (elapsed>=6) { [self stopPreview];preview=NO;force=YES; }
        else {
            self.previewMinute=fmax(0,elapsed)/6.0*1440;
            snapshot=Request(@"preview",@{@"minute":@(self.previewMinute)});
        }
    }
    BOOL wasPaused=[self.snapshot[@"settings"][@"paused"] boolValue];
    BOOL pausedNow=[snapshot[@"settings"][@"paused"] boolValue];
    BOOL changedPause=self.snapshot && wasPaused!=pausedNow;
    if ((pausedNow || preview) && self.sweepController.active) [self.sweepController cancel];
    self.snapshot=snapshot;
    self.settings=[snapshot[@"settings"] mutableCopy];
    double amount=[snapshot[@"effective"] doubleValue];
    double green=[self.settings[@"falloff"][@"green"] doubleValue];
    double blue=[self.settings[@"falloff"][@"blue"] doubleValue];
    if (green!=self.channelFilter.greenMidpoint || blue!=self.channelFilter.blueMidpoint) {
        self.channelFilter.greenMidpoint=green;self.channelFilter.blueMidpoint=blue;self.channelFilter.dirty=YES;
    }
    [self.sweepController setTargetIntensity:amount greenMidpoint:green blueMidpoint:blue];
    if (changedPause) {
        NSMutableArray *views=[NSMutableArray array];
        [self.overlays forEachContent:^(NSView *content) {
            if ([content isKindOfClass:RedOverlayWebView.class]) [views addObject:content];
        }];
        BOOL started=wasPaused && !pausedNow && !preview && [self.sweepController beginWithViews:views];
        for (RedOverlayWebView *view in views) if (!started || !view.readyForSweep)
            [view setChannelEnabled:!pausedNow animate:NO];
    }
    // Ease into the live sample for 300 ms, then follow the playhead directly.
    if (preview) [self.channelFilter applyPreview:amount progress:(NSProcessInfo.processInfo.systemUptime-self.previewStart)/0.3 force:force];
    else if (!self.sweepController.active) [self.channelFilter transitionTo:amount force:force];
    BOOL paused=[snapshot[@"settings"][@"paused"] boolValue];
    self.maximumSlider.doubleValue=[snapshot[@"settings"][@"maximum"] doubleValue];
    self.maximumLabel.stringValue=[NSString stringWithFormat:@"%.0f%%",self.maximumSlider.doubleValue*100];
    self.shortcutButton.title=snapshot[@"settings"][@"shortcut"][@"label"];
    self.shortcutButton.imagePosition=NSNoImage;
    SetIcon(self.toggleButton,@"red-sunset",paused ? @"Resume" : @"Pause");
    self.toggleButton.contentTintColor=paused ? NSColor.secondaryLabelColor : NSColor.labelColor;
    ((RedIconButton *)self.toggleButton).selectedBorder=!paused;
    self.toggleButton.accessibilityValue=paused ? @"Off" : @"On";
    [self.toggleButton setNeedsDisplay:YES];
    SetIcon(self.previewButton,preview ? @"stop" : @"eye",preview ? @"Stop preview" : @"Preview day");
    NSMutableArray *messages=[NSMutableArray array];
    for (NSString *m in @[self.actionError ?: @"",self.hotkeyError ?: @"",self.channelFilter.error ?: @"",self.backdropFilter.error ?: @"",snapshot[@"warning"] ?: @""]) if (m.length) [messages addObject:m];
    self.lastError=[messages componentsJoinedByString:@"\n"];
    self.warningButton.hidden=!self.lastError.length;
    self.maximumLabel.hidden=self.lastError.length>0;
    self.status.button.appearsDisabled=paused && !preview;
    self.status.button.toolTip=preview ? @"Previewing" : (paused ? @"Paused" : @"Scheduled");
    self.status.button.accessibilityValue=[NSString stringWithFormat:@"%@ %.0f%%",self.status.button.toolTip,amount*100];

    if (!self.recording) {
        self.shortcutText=snapshot[@"settings"][@"shortcut"][@"label"];
    }
    [self publishEditor];
}
- (void)openShortcut:(id)sender { [self openEditor:nil]; [self recordShortcut:nil]; }
- (void)showError:(id)sender {
    NSAlert *alert=[NSAlert new];alert.messageText=@"Red";alert.informativeText=self.lastError ?: @"";
    [alert addButtonWithTitle:@"OK"];[alert runModal];
}
- (void)toggle:(id)sender {
    [self stopPreview];
    NSDictionary *next=Request(@"toggle",nil);
    self.actionError=next[@"error"] ?: @"";
    self.editorMessage=self.actionError;
    [self refresh:next force:YES];
}
- (void)maximumChanged:(NSSlider *)sender {
    NSMutableDictionary *next=[self.settings mutableCopy];next[@"maximum"]=@(round(sender.doubleValue*100)/100);
    [self commitSettings:next];
}
- (void)stopPreview {
    [self.previewTimer invalidate];self.previewTimer=nil;self.previewMinute=0;
}
- (void)preview:(id)sender {
    if (self.previewTimer) [self stopPreview];
    else {
        self.previewStart=NSProcessInfo.processInfo.systemUptime;
        [self.channelFilter beginPreview];
        self.previewTimer=[NSTimer timerWithTimeInterval:1.0/60.0 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:self.previewTimer forMode:NSRunLoopCommonModes];
    }
    [self tick:nil];
}
- (void)commitSettings:(NSMutableDictionary *)settings {
    NSDictionary *next=Request(@"settings",settings);
    self.actionError=next[@"error"] ?: @"";
    self.settings=[next[@"settings"] mutableCopy];
    self.editorMessage=self.actionError;
    [self refresh:next force:NO];
}
// Bundle-local UI only. The native store remains authoritative; messages edit one field
// at a time so a drag cannot overwrite a concurrent menu-bar or shortcut change.
- (NSDictionary *)editorState {
    NSDateComponents *now=[[NSCalendar currentCalendar] components:NSCalendarUnitHour|NSCalendarUnitMinute fromDate:[NSDate date]];
    return @{@"settings":self.settings ?: @{}, @"minute":@(self.previewTimer ? self.previewMinute : now.hour*60+now.minute),
             @"preview":@(self.previewTimer!=nil), @"recording":@(self.recording),
             @"shortcutText":self.shortcutText ?: self.settings[@"shortcut"][@"label"] ?: @"",
             @"message":self.editorMessage.length ? self.editorMessage : (self.lastError ?: @"")};
}
- (void)publishEditor {
    if (!self.editorReady || !self.window.visible) return;
    NSData *data=[NSJSONSerialization dataWithJSONObject:[self editorState] options:0 error:nil];
    NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!json || [json isEqual:self.lastEditorJSON]) return;
    self.lastEditorJSON=json;
    [self.webView evaluateJavaScript:[NSString stringWithFormat:@"window.redReceive(%@)",json] completionHandler:nil];
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message replyHandler:(void (^)(id, NSString *))reply {
    if (!message.frameInfo.isMainFrame || message.webView!=self.webView || ![message.body isKindOfClass:NSDictionary.class]) {
        reply(nil,@"Invalid editor message."); return;
    }
    NSDictionary *body=message.body;
    NSString *action=body[@"action"];
    if (![action isKindOfClass:NSString.class]) {reply(nil,@"Invalid editor action.");return;}
    if ([action isEqual:@"ready"]) {self.editorReady=YES;self.lastEditorJSON=nil;}
    else if ([action isEqual:@"presented"]) self.webView.alphaValue=1;
    else if ([action isEqual:@"theme"]) {
        id theme=body[@"value"];
        if (![theme isKindOfClass:NSString.class] || ![@[@"auto",@"light",@"dark"] containsObject:theme]) {
            reply(nil,@"Invalid editor theme.");return;
        }
        [[NSUserDefaults standardUserDefaults] setObject:theme forKey:@"RedEditorTheme"];
        // Keep recovery reloads aligned with the most recently selected theme.
        WKUserContentController *scripts=self.webView.configuration.userContentController;
        [scripts removeAllUserScripts];
        NSString *source=[NSString stringWithFormat:@"window.redInitialTheme='%@';",theme];
        [scripts addUserScript:[[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
        self.window.appearance=[theme isEqual:@"auto"] ? nil :
            [NSAppearance appearanceNamed:[theme isEqual:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    }
    else if ([action isEqual:@"toggle"]) [self toggle:nil];
    else if ([action isEqual:@"preview"]) [self preview:nil];
    else if ([action isEqual:@"shortcut"]) [self recordShortcut:nil];
    else if ([action isEqual:@"done"]) {reply([self editorState],nil);[self.window performClose:nil];return;}
    else if ([action isEqual:@"quit"]) {reply([self editorState],nil);[self quit:nil];return;}
    else if ([action isEqual:@"points"] || [action isEqual:@"maximum"] || [action isEqual:@"falloff"]) {
        id value=body[@"value"];
        if (([action isEqual:@"points"] && ![value isKindOfClass:NSArray.class]) ||
            ([action isEqual:@"maximum"] && ![value isKindOfClass:NSNumber.class]) ||
            ([action isEqual:@"falloff"] && ![value isKindOfClass:NSDictionary.class])) {reply(nil,@"Invalid editor value.");return;}
        NSMutableDictionary *next=[self.settings mutableCopy];next[action]=value;
        [self commitSettings:next];
    } else {reply(nil,@"Unknown editor action.");return;}
    reply([self editorState],nil);
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    NSURL *index=[[NSBundle mainBundle] URLForResource:@"index" withExtension:@"html" subdirectory:@"Editor"];
    decision(action.request.URL.isFileURL && [action.request.URL.path isEqual:index.path] ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    self.editorReady=NO;self.lastEditorJSON=nil;webView.alphaValue=0;[webView reload];
}
- (void)openEditor:(id)sender {
    [self.popover performClose:nil];
    if (!self.window) {
        self.window=[[RedWindow alloc] initWithContentRect:NSMakeRect(0,0,500,419) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
        self.window.title=@"Red";self.window.titleVisibility=NSWindowTitleHidden;self.window.releasedWhenClosed=NO;self.window.delegate=self;
        NSString *theme=[[NSUserDefaults standardUserDefaults] stringForKey:@"RedEditorTheme"];
        if (![@[@"auto",@"light",@"dark"] containsObject:theme]) theme=nil;
        self.window.appearance=(!theme || [theme isEqual:@"auto"]) ? nil :
            [NSAppearance appearanceNamed:[theme isEqual:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
        // Match the CSS canvas even before WebKit has a document to draw.
        self.window.backgroundColor=[NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
            BOOL dark=[[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
            return dark ? [NSColor colorWithSRGBRed:32.0/255 green:33.0/255 blue:36.0/255 alpha:1]
                        : [NSColor colorWithSRGBRed:250.0/255 green:250.0/255 blue:251.0/255 alpha:1];
        }];
        WKWebViewConfiguration *configuration=[WKWebViewConfiguration new];
        if (theme) {
            // Validated enum only; seed React before its first render.
            NSString *source=[NSString stringWithFormat:@"window.redInitialTheme='%@';",theme];
            [configuration.userContentController addUserScript:[[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
        }
        [configuration.userContentController addScriptMessageHandlerWithReply:self contentWorld:WKContentWorld.pageWorld name:@"red"];
        self.webView=[[RedEditorWebView alloc] initWithFrame:self.window.contentView.bounds configuration:configuration];
        // Keep rendering active, but conceal the initial blank WebKit surface.
        // The editor reveals itself after its first themed render.
        self.webView.alphaValue=0;
        self.webView.navigationDelegate=self;
        self.webView.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        [self.window.contentView addSubview:self.webView];
        NSURL *index=[[NSBundle mainBundle] URLForResource:@"index" withExtension:@"html" subdirectory:@"Editor"];
        if (index) [self.webView loadFileURL:index allowingReadAccessToURL:index.URLByDeletingLastPathComponent];
        else {
            self.webView.alphaValue=1;
            NSTextField *error=Label(@"Editor assets are missing. Rebuild Red with make build.",NSMakeRect(20,170,460,40),13);
            [self.window.contentView addSubview:error];
        }
        [self.window center];
    }
    [NSApp activateIgnoringOtherApps:YES];
    // WebKit may suspend animation frames in an unordered window. Show the
    // already-themed native canvas now; reveal only web content on presented.
    [self.window makeKeyAndOrderFront:nil];
    [self publishEditor];
}
- (void)showShortcut:(NSString *)text recording:(BOOL)recording {
    self.shortcutText=text ?: @"";
    [self publishEditor];
}
- (void)stopRecording {
    if (self.keyMonitor) [NSEvent removeMonitor:self.keyMonitor];
    self.keyMonitor=nil;self.recording=NO;
    [self showShortcut:self.settings[@"shortcut"][@"label"] recording:NO];
    if ([self.editorMessage isEqual:@"Esc to cancel"]) self.editorMessage=@"";
    [self publishEditor];
}
- (void)recordShortcut:(id)sender {
    if (self.recording) {[self stopRecording];return;}
    [self.window makeFirstResponder:nil];
    self.recording=YES;[self showShortcut:@"Press keys…" recording:YES];
    self.editorMessage=@"Esc to cancel";
    [self publishEditor];
    __weak RedApp *weakSelf=self;
    self.keyMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown|NSEventMaskFlagsChanged handler:^NSEvent *(NSEvent *event) {
        RedApp *app=weakSelf;
        if (event.type==NSEventTypeKeyDown && event.keyCode==kVK_Escape) {[app stopRecording];app.editorMessage=@"";[app publishEditor];return nil;}
        int flags=0;
        if (event.modifierFlags & NSEventModifierFlagCommand) flags|=1;
        if (event.modifierFlags & NSEventModifierFlagOption) flags|=2;
        if (event.modifierFlags & NSEventModifierFlagControl) flags|=4;
        if (event.modifierFlags & NSEventModifierFlagShift) flags|=8;
        NSString *modifiers=[NSString stringWithFormat:@"%@%@%@%@",(flags&4)?@"⌃":@"",(flags&2)?@"⌥":@"",(flags&8)?@"⇧":@"",(flags&1)?@"⌘":@""];
        if (event.type==NSEventTypeFlagsChanged) {
            [app showShortcut:modifiers.length ? [modifiers stringByAppendingString:@"…"] : @"Press keys…" recording:YES];
            return event;
        }
        if (!(flags&5)) {app.editorMessage=@"Include ⌘ or ⌃";[app publishEditor];return nil;}
        NSString *key=event.charactersIgnoringModifiers.uppercaseString;
        if (!key.length || [key characterAtIndex:0]<32 || [key characterAtIndex:0]>=0xF700) key=[NSString stringWithFormat:@"Key %d",event.keyCode];
        NSString *label=[NSString stringWithFormat:@"%@%@%@%@%@",(flags&4)?@"⌃":@"",(flags&2)?@"⌥":@"",(flags&8)?@"⇧":@"",(flags&1)?@"⌘":@"",key];
        NSDictionary *candidate=@{@"keyCode":@(event.keyCode),@"modifiers":@(flags),@"label":label};
        NSDictionary *old=app.settings[@"shortcut"];
        BOOL same=[old[@"keyCode"] isEqual:candidate[@"keyCode"]] && [old[@"modifiers"] isEqual:candidate[@"modifiers"]];
        if (!same || !app.hotkey) {
            if (![app registerShortcut:candidate]) {app.editorMessage=app.hotkeyError;[app publishEditor];return nil;}
        }
        NSMutableDictionary *next=[app.settings mutableCopy];next[@"shortcut"]=candidate;
        [app commitSettings:next];
        if (app.actionError.length && !same) [app registerShortcut:old];
        [app stopRecording];return nil;
    }];
}
- (void)windowWillClose:(NSNotification *)notification {
    [self stopRecording];
    self.editorReady=NO;self.lastEditorJSON=nil;
    [self.webView.configuration.userContentController removeScriptMessageHandlerForName:@"red" contentWorld:WKContentWorld.pageWorld];
    [self.webView stopLoading];[self.webView removeFromSuperview];
    self.webView.navigationDelegate=nil;self.webView=nil;self.window=nil;
}
- (void)windowDidResignKey:(NSNotification *)notification { if (self.recording) [self stopRecording]; }
- (void)quit:(id)sender { [NSApp terminate:nil]; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    self.terminating=YES;[self.timer invalidate];[self stopPreview];
    [self.sweepController cancel];[self.overlays hide];[self.backdropFilter shutdown];[self.channelFilter shutdown];
    return NSTerminateNow;
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    [self removePopoverMonitors];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    [self stopRecording];if (self.hotkey) UnregisterEventHotKey(self.hotkey);
    if (self.hotkeyHandler) RemoveEventHandler(self.hotkeyHandler);
    CGDisplayRemoveReconfigurationCallback(DisplayChanged,NULL);
}
@end

void red_run(RedSettingsStore *store, int showSettings) {
    @autoreleasepool {
        RequestStore=store;
        [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        RedApp *delegate=[RedApp new];delegate.showSettingsAtLaunch=showSettings;NSApp.delegate=delegate;[NSApp run];
        RequestStore=nil;
    }
}
int red_diagnose(void) { return RedChannelFilterDiagnose(); }
void red_reset(void) { RedChannelFilterReset(); }
void red_request_quit(void) { dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; }); }
