#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, RedBackdropEasing) {
    RedBackdropEasingLinear,
    RedBackdropEasingSmooth,
    RedBackdropEasingSnap
};

// Native-only scaffold. No persistence or UI enablement is wired up yet.
@interface RedBackdropConfiguration : NSObject <NSCopying>
@property BOOL enabled;                 // NO by default
@property BOOL allDisplays;             // YES by default
// Independent normalized rectangles, bottom-left origin; both default full display.
@property CGRect channelMaskRect;
@property CGRect blurMaskRect;
@property CGFloat channelFeatherPoints; // inward feather; default 80
@property CGFloat blurFeatherPoints;
@property double redGain;               // 0...1; default 1
@property double greenGain;
@property double blueGain;
@property CGFloat blurRadius;           // 0...100; default 0
@end

// Main-thread only. Independent of gamma tables, web content, and schedules.
// init and disabled configuration changes create no windows, observers, or timers.
@interface RedBackdropFilter : NSObject
@property (readonly) RedBackdropConfiguration *configuration; // returns a copy
@property (readonly) NSUInteger windowCount;
@property (readonly, getter=isAnimating) BOOL animating;
@property (readonly, copy) NSString *error;
- (void)applyConfiguration:(RedBackdropConfiguration *)configuration;
// Independent, concurrent, retargetable transitions on one 60 Hz target driver.
// Disabled calls only store the corresponding target; neither effect is enabled.
- (void)animateChannelMaskToRect:(CGRect)rect duration:(NSTimeInterval)duration easing:(RedBackdropEasing)easing;
- (void)animateBlurMaskToRect:(CGRect)rect duration:(NSTimeInterval)duration easing:(RedBackdropEasing)easing;
// Web-sampled crescent geometry, applied only to the matching physical display.
// The caller owns the common timeline and gain envelope; this never enables itself.
- (void)applySweepFrame:(NSDictionary *)frame displayID:(NSNumber *)displayID greenGain:(double)green blueGain:(double)blue blurRadius:(double)radius;
// Remove the temporary channel surfaces while residual blur continues.
- (void)retireChannel;
- (void)disable;
- (void)shutdown;
@end
