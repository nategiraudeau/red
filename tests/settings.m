#import "../cmd/red/settings.h"
#import "../cmd/red/channel_math.h"
#include <assert.h>
#include <sys/stat.h>

static NSDictionary *TestPoint(int minute, double intensity) {return @{@"minute":@(minute),@"intensity":@(intensity)};}
static NSMutableDictionary *Defaults(void) {return [RedDefaultSettings() mutableCopy];}
static void Near(double actual, double expected) {assert(fabs(actual-expected)<1e-10);}
static NSDate *Date(NSString *value) {return [[NSISO8601DateFormatter new] dateFromString:value];}
static void Invalid(id value) {NSError *error=nil;assert(!RedValidateSettings(value,&error) && error.localizedDescription.length);}
int main(void) { @autoreleasepool {
    NSArray *points=@[TestPoint(360,0),TestPoint(1080,1)];
    double minutes[]={0,180,360,720,1080,1260,1440,-180};
    double expected[]={.5,.25,0,.5,1,.75,.5,.75};
    for(int i=0;i<8;i++) Near(RedCurve(points,minutes[i]),expected[i]);
    for(NSNumber *minute in @[@0,@300,@900,@1439]) Near(RedCurve(@[TestPoint(900,.7)],minute.doubleValue),.7);
    Near(RedCurve(@[],0),0);
    NSMutableDictionary *settings=Defaults();settings[@"maximum"]=@.8;
    NSTimeZone *utc=[NSTimeZone timeZoneForSecondsFromGMT:0];
    NSDate *morning=Date(@"2026-09-21T07:00:00Z");
    Near(RedEffective(settings,morning,utc),0);
    settings[@"paused"]=@NO;Near(RedEffective(settings,morning,utc),.4);
    settings[@"paused"]=@YES;Near(RedEffective(settings,morning,utc),0);
    Near(RedPreview(settings,420),.4);assert([settings[@"paused"] boolValue]);
    settings[@"points"]=@[TestPoint(200,.4)];settings[@"maximum"]=@.6;
    Near(RedPreview(settings,0),.24);Near(RedPreview(settings,900),.24);
    settings[@"maximum"]=@0;Near(RedPreview(settings,720),0);
    settings=Defaults();settings[@"paused"]=@NO;settings[@"points"]=@[TestPoint(0,0),TestPoint(180,1),TestPoint(720,0)];
    NSTimeZone *ny=[NSTimeZone timeZoneWithName:@"America/New_York"];
    Near(RedEffective(settings,Date(@"2026-11-01T05:30:00Z"),ny),RedEffective(settings,Date(@"2026-11-01T06:30:00Z"),ny));
    Near(RedEffective(settings,Date(@"2026-11-01T05:30:00Z"),ny),.5);
    assert(RedEffective(settings,morning,utc)!=RedEffective(settings,morning,ny));
    for(NSNumber *midpoint in @[@0,@.01,@.1,@.3,@.5,@.7,@.9,@.99,@1]) {
        double m=midpoint.doubleValue;
        Near(ChannelGain(0,m),1);Near(ChannelGain(1,m),0);
        if(m>0 && m<1) Near(ChannelGain(m,m),.5);
    }
    Near(ChannelGain(.01,0),0);Near(ChannelGain(.99,1),1);assert(ChannelGain(.4,.3)<ChannelGain(.4,.7));
    Invalid(@[]);Invalid(NSNull.null);
    for(id invalid in @[@(-.01),@1.01,@(NAN),@(INFINITY),@YES,@"0.5",NSNull.null]) {
        settings=Defaults();settings[@"maximum"]=invalid;Invalid(settings);
        settings=Defaults();settings[@"falloff"]=@{@"green":@.5,@"blue":invalid};Invalid(settings);
    }
    for(id invalid in @[@[],@[TestPoint(0,0),TestPoint(0,1)],@[TestPoint(1440,.5)],@[TestPoint(-1,.5)],@[TestPoint(0,-.1)],@[@{@"minute":@.5,@"intensity":@1}],@[@"bad"],NSNull.null]) {
        settings=Defaults();settings[@"points"]=invalid;Invalid(settings);
    }
    NSMutableArray *tooMany=[NSMutableArray array];for(int i=0;i<1441;i++) [tooMany addObject:TestPoint(i,0)];
    settings=Defaults();settings[@"points"]=tooMany;Invalid(settings);
    settings=Defaults();settings[@"version"]=@99;Invalid(settings);
    settings=Defaults();settings[@"paused"]=@1;Invalid(settings);
    for(id shortcut in @[@{@"keyCode":@15,@"modifiers":@8,@"label":@"R"},@{@"keyCode":@128,@"modifiers":@15,@"label":@"R"},@{@"keyCode":@15,@"modifiers":@15,@"label":@""},NSNull.null]) {
        settings=Defaults();settings[@"shortcut"]=shortcut;Invalid(settings);
    }
    settings=Defaults();NSMutableDictionary *mutablePoint=[TestPoint(1200,1) mutableCopy];
    settings[@"points"]=@[mutablePoint,TestPoint(0,0)];
    NSDictionary *normalized=RedValidateSettings(settings,NULL);assert([normalized[@"points"][0][@"minute"] intValue]==0);
    mutablePoint[@"intensity"]=@.4;Near([normalized[@"points"][1][@"intensity"] doubleValue],1);

    NSFileManager *files=NSFileManager.defaultManager;
    NSString *directory=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *path=[directory stringByAppendingPathComponent:@"nested/settings.json"];
    RedSettingsStore *store=[[RedSettingsStore alloc] initWithPath:path];
    assert(store.shouldOpenEditor && !store.warning.length && [store.settings[@"paused"] boolValue]);
    settings=Defaults();settings[@"maximum"]=@.37;settings[@"paused"]=@NO;settings[@"points"]=@[TestPoint(77,.4)];settings[@"falloff"]=@{@"green":@.7,@"blue":@.3};
    assert([store commit:settings error:NULL]);
    RedSettingsStore *loaded=[[RedSettingsStore alloc] initWithPath:path];
    assert(!loaded.shouldOpenEditor && !loaded.warning.length && [loaded.settings isEqual:settings]);
    struct stat info;assert(stat(path.fileSystemRepresentation,&info)==0 && (info.st_mode&0777)==0600);
    NSData *before=[NSData dataWithContentsOfFile:path];
    settings[@"maximum"]=@2;assert(![store commit:settings error:NULL]);
    assert([before isEqual:[NSData dataWithContentsOfFile:path]] && [store.settings isEqual:loaded.settings]);
    NSMutableDictionary *legacy=Defaults();[legacy removeObjectForKey:@"falloff"];
    assert([[NSJSONSerialization dataWithJSONObject:legacy options:0 error:NULL] writeToFile:path atomically:YES]);
    loaded=[[RedSettingsStore alloc] initWithPath:path];assert(!loaded.warning.length);
    assert(([loaded.settings[@"falloff"] isEqual:@{@"green":@.5,@"blue":@.5}]));
    for(NSNumber *value in @[@0,@.01,@.99,@1]) {
        settings=Defaults();settings[@"falloff"]=@{@"green":value,@"blue":value};
        assert([store commit:settings error:NULL]);loaded=[[RedSettingsStore alloc] initWithPath:path];
        assert([loaded.settings[@"falloff"] isEqual:settings[@"falloff"]]);
    }
    assert([@"broken" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    loaded=[[RedSettingsStore alloc] initWithPath:path];
    assert(loaded.warning.length && loaded.shouldOpenEditor && [loaded.settings[@"paused"] boolValue]);
    assert([[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] isEqual:@"broken"]);
    assert([loaded commit:RedDefaultSettings() error:NULL] && !loaded.warning.length);
    BOOL backedUp=NO;
    for(NSString *file in [files contentsOfDirectoryAtPath:path.stringByDeletingLastPathComponent error:NULL]) {
        if([file hasPrefix:@"settings.json.invalid-"]) {
            backedUp=YES;assert([[NSString stringWithContentsOfFile:[path.stringByDeletingLastPathComponent stringByAppendingPathComponent:file] encoding:NSUTF8StringEncoding error:NULL] isEqual:@"broken"]);
        }
        assert(![file hasPrefix:@".settings-"]);
    }
    assert(backedUp);
    // A failed save cannot publish unsaved settings or leave a temporary file.
    NSString *blocked=[directory stringByAppendingPathComponent:@"blocked"];
    assert([@"file" writeToFile:blocked atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    RedSettingsStore *failed=[[RedSettingsStore alloc] initWithPath:[blocked stringByAppendingPathComponent:@"settings.json"]];
    NSDictionary *snapshot=[failed handleEvent:@"toggle" payload:nil];
    assert([snapshot[@"error"] length] && [snapshot[@"settings"][@"paused"] boolValue]);
    // A directory in place of the settings file forces rename failure after staging.
    NSString *destination=[directory stringByAppendingPathComponent:@"as-directory"];
    assert([files createDirectoryAtPath:destination withIntermediateDirectories:YES attributes:nil error:NULL]);
    failed=[[RedSettingsStore alloc] initWithPath:destination];
    assert(![failed commit:RedDefaultSettings() error:NULL] && failed.warning.length);
    for(NSString *file in [files contentsOfDirectoryAtPath:directory error:NULL]) assert(![file hasPrefix:@".settings-"]);
    // Exercise the event API used by AppKit, including persisted toggles and preview.
    store=[[RedSettingsStore alloc] initWithPath:path];
    snapshot=[store handleEvent:@"preview" payload:@{@"minute":@0}];Near([snapshot[@"effective"] doubleValue],1);
    assert([snapshot[@"settings"][@"paused"] boolValue]);
    snapshot=[store handleEvent:@"toggle" payload:nil];assert(![snapshot[@"settings"][@"paused"] boolValue] && ![snapshot[@"error"] length]);
    loaded=[[RedSettingsStore alloc] initWithPath:path];assert(![loaded.settings[@"paused"] boolValue]);
    settings=Defaults();settings[@"paused"]=@NO;settings[@"points"]=@[TestPoint(0,.4)];settings[@"falloff"]=@{@"green":@.7,@"blue":@.3};
    snapshot=[store handleEvent:@"settings" payload:settings];Near([snapshot[@"effective"] doubleValue],.4);
    Near([snapshot[@"gains"][1] doubleValue],ChannelGain(.4,.7));Near([snapshot[@"gains"][2] doubleValue],ChannelGain(.4,.3));
    snapshot=[store handleEvent:@"tick" payload:@{@"timezone":@"America/New_York"}];Near([snapshot[@"effective"] doubleValue],.4);
    assert([files removeItemAtPath:directory error:NULL]);
    puts("Native settings: validation, schedule, DST, falloff, legacy loading, atomic saves, backups and events passed.");
} return 0;}
