#pragma once
#import <Foundation/Foundation.h>

NSDictionary *RedDefaultSettings(void);
// Returns a detached, normalized settings value, or nil with a validation error.
NSDictionary *RedValidateSettings(id value, NSError **error);
double RedCurve(NSArray<NSDictionary *> *points, double minute);
double RedPreview(NSDictionary *settings, double minute);
double RedEffective(NSDictionary *settings, NSDate *date, NSTimeZone *zone);

// All access is serialized by the AppKit main run loop.
@interface RedSettingsStore : NSObject
@property (readonly, copy) NSDictionary *settings;
@property (readonly, copy) NSString *warning;
@property (readonly, copy) NSString *path;
@property (readonly) BOOL shouldOpenEditor;
- (instancetype)initWithPath:(NSString *)path;
- (BOOL)commit:(id)value error:(NSError **)error;
- (NSDictionary *)handleEvent:(NSString *)event payload:(NSDictionary *)payload;
@end
