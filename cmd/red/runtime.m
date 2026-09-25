#import "runtime.h"
#include <sys/file.h>
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>
#include <errno.h>

static NSError *RuntimeError(NSString *message) {
    return [NSError errorWithDomain:@"RedRuntime" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
@implementation RedLaunchOptions
+ (instancetype)parse:(NSArray<NSString *> *)arguments error:(NSError **)error {
    RedLaunchOptions *options=[self new];options.configPath=@"";
    for (NSUInteger i=0;i<arguments.count;i++) {
        NSString *arg=arguments[i];
        if ([arg isEqual:@"--"]) break;
        if (![arg hasPrefix:@"-"]) break;
        NSString *flag=[arg substringFromIndex:[arg hasPrefix:@"--"] ? 2 : 1];
        NSRange equals=[flag rangeOfString:@"="];
        NSString *value=equals.location==NSNotFound ? nil : [flag substringFromIndex:equals.location+1];
        if (value) flag=[flag substringToIndex:equals.location];
        if ([flag isEqual:@"help"] || [flag isEqual:@"h"]) {options.help=YES;return options;}
        if ([flag isEqual:@"config"]) {
            if (!value && i+1<arguments.count) value=arguments[++i];
            if (!value) {if(error) *error=RuntimeError(@"--config requires a settings path");return nil;}
            options.configPath=value;continue;
        }
        if (![@[@"diagnose",@"reset",@"settings"] containsObject:flag]) {
            if(error) *error=RuntimeError([@"Unknown option: " stringByAppendingString:arg]);return nil;
        }
        BOOL enabled=YES;
        if (value) {
            if ([@[@"true",@"1",@"t",@"TRUE",@"True",@"T"] containsObject:value]) enabled=YES;
            else if ([@[@"false",@"0",@"f",@"FALSE",@"False",@"F"] containsObject:value]) enabled=NO;
            else {if(error) *error=RuntimeError([@"Invalid boolean option: " stringByAppendingString:arg]);return nil;}
        }
        if ([flag isEqual:@"diagnose"]) options.diagnose=enabled;
        else if ([flag isEqual:@"reset"]) options.reset=enabled;
        else options.showSettings=enabled;
    }
    return options;
}
@end

int RedAcquireInstanceLock(NSString *directory, NSError **error) {
    if (![NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:error]) return -1;
    int fd=open([directory stringByAppendingPathComponent:@"app.lock"].fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC,0600);
    if (fd<0) {if(error) *error=RuntimeError([NSString stringWithUTF8String:strerror(errno)]);return -1;}
    if (flock(fd,LOCK_EX|LOCK_NB)<0) {
        int failure=errno;close(fd);
        if(error) *error=RuntimeError(failure==EWOULDBLOCK ? @"Red is already running. Use its menu bar icon, or quit it before resetting colors." : [NSString stringWithUTF8String:strerror(failure)]);
        return -1;
    }
    return fd;
}

@implementation RedTerminationSignals {
    NSMutableArray *sources;
    struct sigaction previous[3];
}
static const int TerminationSignals[]={SIGINT,SIGTERM,SIGHUP};
- (instancetype)initWithHandler:(dispatch_block_t)handler {
    if ((self=[super init])) {
        sources=[NSMutableArray array];
        for (NSUInteger i=0;i<3;i++) {
            struct sigaction ignored={0};ignored.sa_handler=SIG_IGN;sigemptyset(&ignored.sa_mask);
            sigaction(TerminationSignals[i],&ignored,&previous[i]);
            dispatch_source_t source=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,TerminationSignals[i],0,dispatch_get_main_queue());
            dispatch_source_set_event_handler(source,handler);[sources addObject:source];dispatch_resume(source);
        }
    }
    return self;
}
- (void)dealloc {
    for (dispatch_source_t source in sources) dispatch_source_cancel(source);
    for (NSUInteger i=0;i<3;i++) sigaction(TerminationSignals[i],&previous[i],NULL);
}
@end
