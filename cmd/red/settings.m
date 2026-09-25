#import "settings.h"
#import "channel_math.h"
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

static NSError *SettingsError(NSString *message) {
    return [NSError errorWithDomain:@"RedSettings" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
static BOOL Reject(NSError **error, NSString *message) {
    if (error) *error=SettingsError(message);
    return NO;
}
static BOOL Number(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value)!=CFBooleanGetTypeID() && isfinite([value doubleValue]);
}
static BOOL Unit(id value) {return Number(value) && [value doubleValue]>=0 && [value doubleValue]<=1;}
static BOOL Integer(id value, double low, double high) {
    return Number(value) && [value doubleValue]>=low && [value doubleValue]<=high && floor([value doubleValue])==[value doubleValue];
}
NSDictionary *RedDefaultSettings(void) {
    return @{@"version":@1,@"paused":@YES,@"maximum":@1,@"falloff":@{@"green":@.5,@"blue":@.5},
        @"points":@[@{@"minute":@0,@"intensity":@1},@{@"minute":@360,@"intensity":@1},
                    @{@"minute":@480,@"intensity":@0},@{@"minute":@1080,@"intensity":@0},@{@"minute":@1320,@"intensity":@1}],
        @"shortcut":@{@"keyCode":@15,@"modifiers":@15,@"label":@"⌃⌥⇧⌘R"}};
}
NSDictionary *RedValidateSettings(id value, NSError **error) {
    NSString *message=nil;
    if (![value isKindOfClass:NSDictionary.class]) {Reject(error,@"settings must be an object");return nil;}
    NSDictionary *s=value, *falloff=s[@"falloff"], *shortcut=s[@"shortcut"];
    NSArray *points=s[@"points"];
    if (!Integer(s[@"version"],1,1)) message=@"unsupported settings version";
    else if (![s[@"paused"] isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)s[@"paused"])!=CFBooleanGetTypeID()) message=@"paused must be a boolean";
    else if (![falloff isKindOfClass:NSDictionary.class] || !Unit(falloff[@"green"]) || !Unit(falloff[@"blue"])) message=@"channel falloff must be between 0 and 1";
    else if (!Unit(s[@"maximum"])) message=@"maximum intensity must be between 0 and 100%";
    else if (![points isKindOfClass:NSArray.class] || points.count<1 || points.count>1440) message=@"add between 1 and 1440 curve points";
    if (message) {Reject(error,message);return nil;}
    NSMutableSet *seen=[NSMutableSet set];
    NSMutableArray *normalized=[NSMutableArray array];
    for (id p in points) {
        if (![p isKindOfClass:NSDictionary.class] || !Integer(p[@"minute"],0,1439) || !Unit(p[@"intensity"])) {
            Reject(error,@"use times from 00:00 to 23:59 and intensities from 0 to 100%");return nil;
        }
        NSNumber *minute=@([p[@"minute"] integerValue]);
        if ([seen containsObject:minute]) {
            Reject(error,[NSString stringWithFormat:@"two points cannot share %02ld:%02ld",minute.integerValue/60,minute.integerValue%60]);return nil;
        }
        [seen addObject:minute];[normalized addObject:@{@"minute":minute,@"intensity":@([p[@"intensity"] doubleValue])}];
    }
    if (![shortcut isKindOfClass:NSDictionary.class] || !Integer(shortcut[@"keyCode"],0,127) ||
        !Integer(shortcut[@"modifiers"],1,15) || !([shortcut[@"modifiers"] intValue]&5)) {
        Reject(error,@"shortcut must include Command or Control");return nil;
    }
    NSString *label=shortcut[@"label"];
    if (![label isKindOfClass:NSString.class] || !label.length || [label lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>80) {
        Reject(error,@"invalid shortcut label");return nil;
    }
    [normalized sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {return [a[@"minute"] compare:b[@"minute"]];}];
    return @{@"version":@1,@"paused":[s[@"paused"] boolValue] ? @YES : @NO,@"maximum":@([s[@"maximum"] doubleValue]),
        @"falloff":@{@"green":@([falloff[@"green"] doubleValue]),@"blue":@([falloff[@"blue"] doubleValue])},
        @"points":[normalized copy],@"shortcut":@{@"keyCode":@([shortcut[@"keyCode"] intValue]),
        @"modifiers":@([shortcut[@"modifiers"] intValue]),@"label":[label copy]}};
}
double RedCurve(NSArray<NSDictionary *> *points, double minute) {
    if (!points.count || !isfinite(minute)) return 0;
    minute=fmod(fmod(minute,1440)+1440,1440);
    for (NSUInteger i=0;i<points.count;i++) {
        NSDictionary *left=points[i], *right=points[(i+1)%points.count];
        double a=[left[@"minute"] doubleValue],b=[right[@"minute"] doubleValue],x=minute;
        if (i==points.count-1) {b+=1440;if(x<a) x+=1440;}
        if (x>=a && x<=b) return [left[@"intensity"] doubleValue]+([right[@"intensity"] doubleValue]-[left[@"intensity"] doubleValue])*(x-a)/(b-a);
    }
    return [points[0][@"intensity"] doubleValue];
}
double RedPreview(NSDictionary *settings, double minute) {
    return [settings[@"maximum"] doubleValue]*RedCurve(settings[@"points"],minute);
}
double RedEffective(NSDictionary *settings, NSDate *date, NSTimeZone *zone) {
    if ([settings[@"paused"] boolValue]) return 0;
    NSCalendar *calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone=zone;
    NSDateComponents *clock=[calendar components:NSCalendarUnitHour|NSCalendarUnitMinute|NSCalendarUnitSecond fromDate:date];
    return RedPreview(settings,clock.hour*60+clock.minute+clock.second/60.0);
}

@interface RedSettingsStore ()
@property (readwrite, copy) NSDictionary *settings;
@property (readwrite, copy) NSString *warning;
@property (readwrite, copy) NSString *path;
@property (readwrite) BOOL shouldOpenEditor;
@property NSTimeZone *zone;
@end
@implementation RedSettingsStore
- (instancetype)initWithPath:(NSString *)path {
    if ((self=[super init])) {
        _path=[path copy];_settings=RedDefaultSettings();_warning=@"";_zone=NSTimeZone.localTimeZone;
        NSError *error=nil;
        NSData *data=[NSData dataWithContentsOfFile:path options:0 error:&error];
        if (!data && [error.domain isEqual:NSCocoaErrorDomain] && error.code==NSFileReadNoSuchFileError) {
            _shouldOpenEditor=YES;return self;
        }
        id value=data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:&error] : nil;
        if (value) {
            // Legacy files omit falloff. Match the old default-on-load behavior,
            // including partial nested objects, while validating every supplied field.
            if ([value isKindOfClass:NSDictionary.class]) {
                NSMutableDictionary *merged=[RedDefaultSettings() mutableCopy];
                [merged addEntriesFromDictionary:value];
                for (NSString *key in @[@"falloff",@"shortcut"]) if ([value[key] isKindOfClass:NSDictionary.class]) {
                    NSMutableDictionary *nested=[RedDefaultSettings()[key] mutableCopy];
                    [nested addEntriesFromDictionary:value[key]];merged[key]=nested;
                }
                value=merged;
            }
            NSDictionary *validated=RedValidateSettings(value,&error);
            if (validated) _settings=validated;
        }
        if (error) {_warning=[@"settings were not loaded: " stringByAppendingString:error.localizedDescription];_shouldOpenEditor=YES;}
    }
    return self;
}
- (BOOL)commit:(id)value error:(NSError **)error {
    NSDictionary *next=RedValidateSettings(value,error);
    if (!next) return NO;
    NSData *json=[NSJSONSerialization dataWithJSONObject:next options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:error];
    if (!json) return NO;
    NSMutableData *data=[json mutableCopy];[data appendBytes:"\n" length:1];
    NSFileManager *files=NSFileManager.defaultManager;
    NSString *directory=self.path.stringByDeletingLastPathComponent;
    if (!directory.length) directory=@".";
    NSError *failure=nil;
    if (![files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&failure])
        return Reject(error,[@"save settings: " stringByAppendingString:failure.localizedDescription]);
    char *temporary=strdup([[directory stringByAppendingPathComponent:@".settings-XXXXXX"] fileSystemRepresentation]);
    int fd=mkstemp(temporary), savedErrno=0;
    if (fd<0) savedErrno=errno;
    else {
        const uint8_t *bytes=data.bytes;NSUInteger remaining=data.length;
        while (remaining) {
            ssize_t written=write(fd,bytes,remaining);
            if (written<0 && errno==EINTR) continue;
            if (written<=0) {savedErrno=written<0 ? errno : EIO;break;}
            bytes+=written;remaining-=written;
        }
        if (!savedErrno && fsync(fd)<0) savedErrno=errno;
        if (close(fd)<0 && !savedErrno) savedErrno=errno;
    }
    if (!savedErrno && self.warning.length && [files fileExistsAtPath:self.path]) {
        NSDateFormatter *formatter=[NSDateFormatter new];formatter.locale=[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat=@"yyyyMMdd-HHmmss.SSS";
        NSString *backup=[self.path stringByAppendingFormat:@".invalid-%@-%@",[formatter stringFromDate:NSDate.date],NSUUID.UUID.UUIDString];
        // Copy first: a failed replacement must leave the original in place.
        if (![files copyItemAtPath:self.path toPath:backup error:&failure]) {
            unlink(temporary);free(temporary);
            return Reject(error,[@"preserve invalid settings: " stringByAppendingString:failure.localizedDescription]);
        }
    }
    if (!savedErrno && rename(temporary,self.path.fileSystemRepresentation)<0) savedErrno=errno;
    unlink(temporary);free(temporary);
    if (savedErrno) return Reject(error,[NSString stringWithFormat:@"save settings: %s",strerror(savedErrno)]);
    self.settings=next;self.warning=@"";
    return YES;
}
- (NSDictionary *)handleEvent:(NSString *)event payload:(NSDictionary *)payload {
    NSError *error=nil;
    if ([event isEqual:@"tick"]) {
        NSString *name=payload[@"timezone"];
        NSTimeZone *zone=[name isKindOfClass:NSString.class] ? [NSTimeZone timeZoneWithName:name] : nil;
        if (zone) self.zone=zone;
    } else if ([event isEqual:@"toggle"]) {
        NSMutableDictionary *next=[self.settings mutableCopy];next[@"paused"]=[next[@"paused"] boolValue] ? @NO : @YES;
        [self commit:next error:&error];
    } else if ([event isEqual:@"settings"]) [self commit:payload error:&error];
    double amount=RedEffective(self.settings,NSDate.date,self.zone);
    if ([event isEqual:@"preview"] && Number(payload[@"minute"])) amount=RedPreview(self.settings,[payload[@"minute"] doubleValue]);
    NSDictionary *falloff=self.settings[@"falloff"];
    return @{@"settings":self.settings,@"effective":@(amount),@"gains":@[@1,@(ChannelGain(amount,[falloff[@"green"] doubleValue])),@(ChannelGain(amount,[falloff[@"blue"] doubleValue]))],
        @"error":error.localizedDescription ?: @"",@"warning":self.warning};
}
@end
