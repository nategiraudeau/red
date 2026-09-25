#import <Cocoa/Cocoa.h>

// Main-thread display-output transform. Owns gamma baselines and transitions;
// it does not create windows or render overlay content.
@interface RedChannelFilter : NSObject
@property double greenMidpoint;
@property double blueMidpoint;
@property BOOL dirty;
@property (readonly, copy) NSString *error;
- (void)transitionTo:(double)amount force:(BOOL)force;
- (void)apply:(double)amount force:(BOOL)force;
- (void)beginPreview;
- (void)applyPreview:(double)amount progress:(double)progress force:(BOOL)force;
- (void)cancelTransition;
- (void)restore;
// Restore on exit, with ColorSync fallback if captured tables cannot be restored.
- (void)shutdown;
@end

int RedChannelFilterDiagnose(void);
void RedChannelFilterReset(void);
