#import "backdrop_filter.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>
#import "sweep_mask.h"

static double RBClamp(double x,double low,double high,double fallback) {
    return isfinite(x) ? fmax(low,fmin(high,x)) : fallback;
}
static CGRect RBRect(CGRect r) {
    double x=RBClamp(r.origin.x,0,1,0), y=RBClamp(r.origin.y,0,1,0);
    return CGRectMake(x,y,RBClamp(r.size.width,0,1-x,0),RBClamp(r.size.height,0,1-y,0));
}
static double RBEase(double t,RedBackdropEasing easing) {
    t=RBClamp(t,0,1,1);
    if(easing==RedBackdropEasingLinear) return t;
    if(easing==RedBackdropEasingSnap) {
        t=RBClamp((t-.45)/.1,0,1,1);
        return t<.5 ? .5*pow(2*t,8) : 1-.5*pow(2*(1-t),8);
    }
    return t*t*(3-2*t);
}
static CGRect RBInterpolate(CGRect a,CGRect b,double t) {
    return CGRectMake(a.origin.x+(b.origin.x-a.origin.x)*t,
        a.origin.y+(b.origin.y-a.origin.y)*t,
        a.size.width+(b.size.width-a.size.width)*t,
        a.size.height+(b.size.height-a.size.height)*t);
}
@implementation RedBackdropConfiguration
- (instancetype)init {
    if((self=[super init])) {
        _allDisplays=YES;_channelMaskRect=_blurMaskRect=CGRectMake(0,0,1,1);
        _channelFeatherPoints=_blurFeatherPoints=80;_redGain=_greenGain=_blueGain=1;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    RedBackdropConfiguration *c=[RedBackdropConfiguration new];
    c.enabled=self.enabled;c.allDisplays=self.allDisplays;
    c.channelMaskRect=self.channelMaskRect;c.blurMaskRect=self.blurMaskRect;
    c.channelFeatherPoints=self.channelFeatherPoints;c.blurFeatherPoints=self.blurFeatherPoints;
    c.redGain=self.redGain;c.greenGain=self.greenGain;c.blueGain=self.blueGain;c.blurRadius=self.blurRadius;return c;
}
@end

// A rectangular alpha mask built from two perpendicular gradients. Geometry-only
// updates allow arbitrary rectangle transitions without per-frame bitmap work.
@interface RBMask : CALayer
@property CAGradientLayer *horizontal;
@property CAGradientLayer *vertical;
- (void)updateRect:(CGRect)rect size:(CGSize)size feather:(CGFloat)feather;
@end
static void RBGradient(CAGradientLayer *layer,double length,double feather,BOOL leading,BOOL trailing) {
    double ramp=length>0 ? fmin(.5,feather/length) : 0;
    BOOL needsColors=!layer.colors || CGColorGetAlpha((__bridge CGColorRef)layer.colors.firstObject)!=(leading && ramp>0 ? 0 : 1)
        || CGColorGetAlpha((__bridge CGColorRef)layer.colors.lastObject)!=(trailing && ramp>0 ? 0 : 1);
    NSMutableArray *colors=needsColors ? [NSMutableArray array] : nil, *locations=[NSMutableArray array];
    // Fixed stop count and alpha profile; only normalized locations change.
    for(int side=0;side<2;side++) for(int i=0;i<=16;i++) {
        double t=i/16.0,s=t*t*(3-2*t);
        double alpha=side==0 ? (leading && ramp>0 ? s : 1) : (trailing && ramp>0 ? 1-s : 1);
        if(needsColors) {
            CGColorRef color=CGColorCreateGenericRGB(1,1,1,alpha);
            [colors addObject:(__bridge id)color];CGColorRelease(color);
        }
        [locations addObject:@(side==0 ? t*ramp : 1-ramp+t*ramp)];
    }
    if(needsColors) layer.colors=colors;
    layer.locations=locations;
}
@implementation RBMask
- (instancetype)init {
    if((self=[super init])) {
        self.horizontal=[CAGradientLayer layer];self.vertical=[CAGradientLayer layer];
        self.horizontal.startPoint=CGPointMake(0,.5);self.horizontal.endPoint=CGPointMake(1,.5);
        self.vertical.startPoint=CGPointMake(.5,0);self.vertical.endPoint=CGPointMake(.5,1);
        self.horizontal.mask=self.vertical;[self addSublayer:self.horizontal];
    }return self;
}
- (void)updateRect:(CGRect)rect size:(CGSize)size feather:(CGFloat)feather {
    self.frame=(CGRect){CGPointZero,size};
    CGRect pixels=CGRectMake(rect.origin.x*size.width,rect.origin.y*size.height,rect.size.width*size.width,rect.size.height*size.height);
    self.horizontal.frame=pixels;self.vertical.frame=(CGRect){CGPointZero,pixels.size};
    self.hidden=CGRectIsEmpty(rect);
    // Display boundaries are fully covered; feather only interior boundaries.
    RBGradient(self.horizontal,pixels.size.width,feather,rect.origin.x>0,CGRectGetMaxX(rect)<1);
    RBGradient(self.vertical,pixels.size.height,feather,rect.origin.y>0,CGRectGetMaxY(rect)<1);
}
@end

typedef NS_ENUM(NSInteger, RBEffect) { RBEffectBlur, RBEffectChannel };
static NSInteger RBLevel(RBEffect effect) {
    return NSStatusWindowLevel-(effect==RBEffectBlur ? 2 : 1);
}
@interface RBWindow : NSPanel
@property RBMask *effectMask;
@property RedSweepMaskLayer *sweepMask;
@property BOOL hasSweepFilters;
@property double sweepGreen;
@property double sweepBlue;
@property double sweepBlur;
@property RBEffect effect;
@property NSNumber *displayID;
@property CALayer *backdrop;
@end
@implementation RBWindow
- (BOOL)canBecomeKeyWindow {return NO;}
- (BOOL)canBecomeMainWindow {return NO;}
@end

static BOOL RBSet(id object,NSString *key,id value) {
    @try {[object setValue:value forKey:key];return YES;}
    @catch(NSException *exception) {return NO;}
}
static id RBFilter(NSString *name) {
    Class cls=NSClassFromString(@"CAFilter");SEL selector=NSSelectorFromString(@"filterWithType:");
    return [cls respondsToSelector:selector] ? ((id(*)(id,SEL,id))objc_msgSend)(cls,selector,name) : nil;
}
static NSArray *RBFilters(RedBackdropConfiguration *c,RBEffect effect) {
    if(effect==RBEffectBlur) {
        if(c.blurRadius<=0) return @[];
        id blur=RBFilter(@"gaussianBlur");
        if(!blur || !RBSet(blur,@"inputRadius",@(c.blurRadius)) || !RBSet(blur,@"inputNormalizeEdges",@YES)) return nil;
        return @[blur];
    }
    id channel=RBFilter(@"colorMatrix");SEL selector=NSSelectorFromString(@"valueWithCAColorMatrix:");
    if(!channel || ![NSValue respondsToSelector:selector]) return nil;
    typedef struct {float values[20];} Matrix;
    Matrix matrix={{c.redGain,0,0,0,0, 0,c.greenGain,0,0,0, 0,0,c.blueGain,0,0, 0,0,0,1,0}};
    id value=((id(*)(id,SEL,Matrix))objc_msgSend)(NSValue.class,selector,matrix);
    if(!RBSet(channel,@"inputColorMatrix",value)) return nil;
    return @[channel];
}
static BOOL RBHostWindow(NSWindow *window) {
    if(!RBSet(window,@"shouldAutoFlattenLayerTree",@NO) ||
       !RBSet(window,@"canHostLayersInWindowServer",@NO) ||
       !RBSet(window,@"canHostLayersInWindowServer",@YES)) return NO;
    typedef int (*Connection)(void);typedef int (*Tags)(int,int,const uint32_t *,int);
    Connection connection=(Connection)dlsym(RTLD_DEFAULT,"CGSMainConnectionID");
    Tags tags=(Tags)dlsym(RTLD_DEFAULT,"CGSSetWindowTags");
    if(connection && tags) {uint32_t bits[2]={0,1u<<23};tags(connection(),(int)window.windowNumber,bits,64);}
    return YES;
}

// Each effect owns its own interpolation state; a shared timer samples both.
@interface RBMaskMotion : NSObject
@property CGRect current;
@property CGRect from;
@property CGRect target;
@property NSTimeInterval start;
@property NSTimeInterval duration;
@property RedBackdropEasing easing;
@property BOOL active;
- (void)sampleAt:(NSTimeInterval)now;
@end
@implementation RBMaskMotion
- (void)sampleAt:(NSTimeInterval)now {
    if(!self.active) return;
    double progress=RBClamp((now-self.start)/self.duration,0,1,1);
    self.current=progress>=1 ? self.target : RBInterpolate(self.from,self.target,RBEase(progress,self.easing));
    if(progress>=1) self.active=NO;
}
@end

@interface RedBackdropFilter ()
@property RedBackdropConfiguration *state;
@property NSMutableArray<RBWindow *> *windows;
@property NSTimer *animationTimer;
@property NSTimer *refreshTimer;
@property BOOL observing;
@property RBMaskMotion *channelMotion;
@property RBMaskMotion *blurMotion;
@property (readwrite,copy) NSString *error;
@property NSMutableDictionary<NSNumber *,NSDictionary *> *sweepFrames;
@property BOOL channelRetired;
@end
@implementation RedBackdropFilter
- (instancetype)init {
    if((self=[super init])) {
        _state=[RedBackdropConfiguration new];_windows=[NSMutableArray array];_error=@"";
        _sweepFrames=[NSMutableDictionary dictionary];
        _channelMotion=[RBMaskMotion new];_blurMotion=[RBMaskMotion new];
        _channelMotion.current=_channelMotion.target=_state.channelMaskRect;
        _blurMotion.current=_blurMotion.target=_state.blurMaskRect;
    }
    return self;
}
- (RedBackdropConfiguration *)configuration {return [self.state copy];}
- (NSUInteger)windowCount {return self.windows.count;}
- (BOOL)isAnimating {return self.animationTimer!=nil;}
- (void)closeSurface:(RBWindow *)window {
    // Detach the window-server effect before releasing its hosting window.
    [CATransaction begin];[CATransaction setDisableActions:YES];
    window.backdrop.filters=nil;window.contentView.layer.mask=nil;
    [window.backdrop removeFromSuperlayer];window.backdrop=nil;
    [CATransaction commit];[CATransaction flush];
    [window orderOut:nil];[window close];
}
- (void)closeSurfaces {
    for(RBWindow *window in self.windows) [self closeSurface:window];[self.windows removeAllObjects];
}
- (void)retireChannel {
    self.channelRetired=YES;
    for(RBWindow *window in self.windows.copy) if(window.effect==RBEffectChannel) {
        [self closeSurface:window];[self.windows removeObject:window];
    }
}
- (void)stopResources {
    [self.sweepFrames removeAllObjects];
    [self.animationTimer invalidate];self.animationTimer=nil;
    self.channelMotion.active=NO;self.blurMotion.active=NO;
    [self.refreshTimer invalidate];self.refreshTimer=nil;
    if(self.observing) {
        [[NSNotificationCenter defaultCenter] removeObserver:self];
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];self.observing=NO;
    }
    [self closeSurfaces];
}
- (void)applyConfiguration:(RedBackdropConfiguration *)configuration {
    NSAssert(NSThread.isMainThread,@"Backdrop operations must run on the main thread");
    [self stopResources];
    self.channelRetired=NO;
    self.state=[configuration copy] ?: [RedBackdropConfiguration new];
    self.state.channelMaskRect=RBRect(self.state.channelMaskRect);
    self.state.blurMaskRect=RBRect(self.state.blurMaskRect);
    self.channelMotion.current=self.channelMotion.target=self.state.channelMaskRect;
    self.blurMotion.current=self.blurMotion.target=self.state.blurMaskRect;
    self.state.channelFeatherPoints=RBClamp(self.state.channelFeatherPoints,0,1000,0);
    self.state.blurFeatherPoints=RBClamp(self.state.blurFeatherPoints,0,1000,0);
    self.state.blurRadius=RBClamp(self.state.blurRadius,0,100,0);
    self.state.redGain=RBClamp(self.state.redGain,0,1,1);
    self.state.greenGain=RBClamp(self.state.greenGain,0,1,1);
    self.state.blueGain=RBClamp(self.state.blueGain,0,1,1);self.error=@"";
    if(!self.state.enabled) return;
    [self rebuildSurfaces];
    if(!self.state.enabled) return;
    [self beginObserving];
}
- (void)beginObserving {
    self.observing=YES;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshRequested:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
    NSNotificationCenter *center=NSWorkspace.sharedWorkspace.notificationCenter;
    for(NSString *name in @[NSWorkspaceActiveSpaceDidChangeNotification,NSWorkspaceDidWakeNotification,NSWorkspaceScreensDidWakeNotification])
        [center addObserver:self selector:@selector(refreshRequested:) name:name object:nil];
}
- (void)fail:(NSString *)message {
    self.error=message;self.state.enabled=NO;[self stopResources];
}
- (void)rebuildSurfaces {
    [self closeSurfaces];if(!self.state.enabled) return;
    @try {
        Class backdropClass=NSClassFromString(@"CABackdropLayer");
        NSArray *blurFilters=RBFilters(self.state,RBEffectBlur), *channelFilters=RBFilters(self.state,RBEffectChannel);
        if(!backdropClass || !blurFilters || !channelFilters) {[self fail:@"Native backdrop filters are unavailable."];return;}
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        [self.channelMotion sampleAt:now];[self.blurMotion sampleAt:now];
        NSArray<NSScreen *> *screens=NSScreen.screens;
        if(!self.state.allDisplays && screens.count) screens=@[screens.firstObject];
        for(NSScreen *screen in screens) for(RBEffect effect=RBEffectBlur;effect<=RBEffectChannel;effect++) {
            if(effect==RBEffectChannel && self.channelRetired) continue;
            NSArray *filters=effect==RBEffectBlur ? blurFilters : channelFilters;
            RBWindow *window=[[RBWindow alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
            window.releasedWhenClosed=NO;[self.windows addObject:window];
            window.opaque=NO;window.hasShadow=NO;window.ignoresMouseEvents=YES;window.hidesOnDeactivate=NO;
            window.floatingPanel=YES;window.animationBehavior=NSWindowAnimationBehaviorNone;
            window.backgroundColor=[NSColor colorWithWhite:1 alpha:.001];
            window.effect=effect;
            window.displayID=screen.deviceDescription[@"NSScreenNumber"];
            // Desktop -> blur -> channel -> web overlay. Distinct levels preserve
            // ordering even when panels are recreated after a Space change.
            window.level=RBLevel(effect);
            NSWindowCollectionBehavior behavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
            if(@available(macOS 13.0,*)) behavior|=NSWindowCollectionBehaviorCanJoinAllApplications;
            window.collectionBehavior=behavior;
            NSView *view=[[NSView alloc] initWithFrame:(NSRect){NSZeroPoint,screen.frame.size}];
            view.wantsLayer=YES;view.layerUsesCoreImageFilters=NO;window.contentView=view;
            CALayer *backdrop=[backdropClass new];backdrop.frame=view.bounds;backdrop.contentsScale=screen.backingScaleFactor;
            window.backdrop=backdrop;
            if(!RBSet(backdrop,@"windowServerAware",@YES)) {[self fail:@"Window-server backdrop hosting is unavailable."];return;}
            RBSet(backdrop,@"groupName",NSUUID.UUID.UUIDString);RBSet(backdrop,@"allowsGroupBlending",@YES);
            RBSet(backdrop,@"allowsGroupOpacity",@YES);RBSet(backdrop,@"allowsInPlaceFiltering",@NO);
            RBSet(backdrop,@"disablesOccludedBackdropBlurs",@YES);RBSet(backdrop,@"ignoresOffscreenGroups",@YES);
            RBSet(backdrop,@"scale",@1.0);RBSet(backdrop,@"bleedAmount",@0.0);backdrop.filters=filters;
            [view.layer addSublayer:backdrop];window.effectMask=[RBMask new];view.layer.mask=window.effectMask;
            [CATransaction begin];[CATransaction setDisableActions:YES];
            [window.effectMask updateRect:[self motionForEffect:effect].current size:view.bounds.size feather:[self featherForEffect:effect]];
            [CATransaction commit];[window displayIfNeeded];
            if(!RBHostWindow(window)) {[self fail:@"Cannot host native backdrop surfaces."];return;}
            [window orderFrontRegardless];
        }
        [self updateAnimationDriver];
        for(NSNumber *displayID in self.sweepFrames.allKeys) {
            NSDictionary *saved=self.sweepFrames[displayID];
            [self applySweepFrame:saved[@"frame"] displayID:displayID greenGain:[saved[@"green"] doubleValue]
                blueGain:[saved[@"blue"] doubleValue] blurRadius:[saved[@"blur"] doubleValue]];
        }
    } @catch(NSException *exception) {[self fail:[NSString stringWithFormat:@"Cannot create backdrop: %@",exception.reason]];}
}
- (void)refreshRequested:(NSNotification *)notification {
    if(!self.state.enabled) return;
    [self.refreshTimer invalidate];__weak RedBackdropFilter *weakSelf=self;
    self.refreshTimer=[NSTimer timerWithTimeInterval:.2 repeats:NO block:^(NSTimer *timer) {
        RedBackdropFilter *owner=weakSelf;owner.refreshTimer=nil;
        [owner rebuildSurfaces];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.refreshTimer forMode:NSRunLoopCommonModes];
}
- (RBMaskMotion *)motionForEffect:(RBEffect)effect {
    return effect==RBEffectBlur ? self.blurMotion : self.channelMotion;
}
- (CGFloat)featherForEffect:(RBEffect)effect {
    return effect==RBEffectBlur ? self.state.blurFeatherPoints : self.state.channelFeatherPoints;
}
- (void)renderMask {
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(RBWindow *window in self.windows)
        [window.effectMask updateRect:[self motionForEffect:window.effect].current
            size:window.contentView.bounds.size feather:[self featherForEffect:window.effect]];
    [CATransaction commit];
}
- (void)animationTick {
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    [self.channelMotion sampleAt:now];[self.blurMotion sampleAt:now];
    [self renderMask];[self updateAnimationDriver];
}
- (void)updateAnimationDriver {
    if(!self.state.enabled || (!self.channelMotion.active && !self.blurMotion.active)) {
        [self.animationTimer invalidate];self.animationTimer=nil;return;
    }
    if(self.animationTimer) return;
    __weak RedBackdropFilter *weakSelf=self;
    self.animationTimer=[NSTimer timerWithTimeInterval:1.0/60.0 repeats:YES block:^(NSTimer *timer) {
        RedBackdropFilter *owner=weakSelf;if(!owner) {[timer invalidate];return;}[owner animationTick];
    }];
    self.animationTimer.tolerance=.001;
    [[NSRunLoop mainRunLoop] addTimer:self.animationTimer forMode:NSRunLoopCommonModes];
}
- (void)animateEffect:(RBEffect)effect toRect:(CGRect)rect duration:(NSTimeInterval)duration easing:(RedBackdropEasing)easing {
    NSAssert(NSThread.isMainThread,@"Backdrop operations must run on the main thread");
    if(self.animationTimer) [self animationTick];
    RBMaskMotion *motion=[self motionForEffect:effect];motion.target=RBRect(rect);motion.active=NO;
    if(effect==RBEffectBlur) self.state.blurMaskRect=motion.target;
    else self.state.channelMaskRect=motion.target;
    if(!self.state.enabled || CGRectEqualToRect(motion.current,motion.target) || !isfinite(duration) || duration<=0) {
        motion.current=motion.target;
        if(self.state.enabled) [self renderMask];
    } else {
        motion.from=motion.current;motion.duration=duration;motion.easing=easing;
        motion.start=NSProcessInfo.processInfo.systemUptime;motion.active=YES;
    }
    [self updateAnimationDriver];
}
- (void)animateChannelMaskToRect:(CGRect)rect duration:(NSTimeInterval)duration easing:(RedBackdropEasing)easing {
    [self animateEffect:RBEffectChannel toRect:rect duration:duration easing:easing];
}
- (void)animateBlurMaskToRect:(CGRect)rect duration:(NSTimeInterval)duration easing:(RedBackdropEasing)easing {
    [self animateEffect:RBEffectBlur toRect:rect duration:duration easing:easing];
}
- (void)disable {
    NSAssert(NSThread.isMainThread,@"Backdrop operations must run on the main thread");
    self.state.enabled=NO;[self stopResources];
}
- (void)applySweepFrame:(NSDictionary *)frame displayID:(NSNumber *)displayID greenGain:(double)green blueGain:(double)blue blurRadius:(double)radius {
    if(!self.state.enabled || !displayID) return;
    self.sweepFrames[displayID]=@{@"frame":[frame copy],@"green":@(green),@"blue":@(blue),@"blur":@(radius)};
    RedBackdropConfiguration *config=[self.state copy];
    config.redGain=1;config.greenGain=RBClamp(green,0,1,1);config.blueGain=RBClamp(blue,0,1,1);config.blurRadius=RBClamp(radius,0,100,0);
    [CATransaction begin];[CATransaction setDisableActions:YES];
    @try {
    for(RBWindow *window in self.windows) if([window.displayID isEqual:displayID]) {
        BOOL filtersChanged=!window.hasSweepFilters || (window.effect==RBEffectBlur
            ? window.sweepBlur!=config.blurRadius
            : window.sweepGreen!=config.greenGain || window.sweepBlue!=config.blueGain);
        NSArray *filters=filtersChanged ? RBFilters(config,window.effect) : window.backdrop.filters;
        if(!window.sweepMask) window.sweepMask=[RedSweepMaskLayer layer];
        BOOL maskReady=[window.sweepMask updateFrame:frame blur:window.effect==RBEffectBlur size:window.contentView.bounds.size];
        if(!filters || !maskReady) {[CATransaction commit];[self fail:@"Cannot render sweep backdrop."];return;}
        if(filtersChanged) {
            window.backdrop.filters=filters;window.hasSweepFilters=YES;
            window.sweepGreen=config.greenGain;window.sweepBlue=config.blueGain;window.sweepBlur=config.blurRadius;
        }
        if(window.contentView.layer.mask!=window.sweepMask) window.contentView.layer.mask=window.sweepMask;
    }
    } @catch(NSException *exception) {
        [CATransaction commit];[self fail:exception.reason ?: @"Cannot render sweep backdrop."];return;
    }
    [CATransaction commit];
}
- (void)shutdown {[self disable];}
- (void)dealloc {
    [_animationTimer invalidate];[_refreshTimer invalidate];
    if(_observing) {[[NSNotificationCenter defaultCenter] removeObserver:self];[NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];}
    for(NSWindow *window in _windows) [window close];
}
@end
