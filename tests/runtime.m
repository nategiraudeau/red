#import "../cmd/red/runtime.h"
#include <assert.h>
#include <signal.h>
#include <unistd.h>

static NSTask *Launch(NSString *executable, NSArray *arguments, NSPipe *output) {
    NSTask *task=[NSTask new];task.executableURL=[NSURL fileURLWithPath:executable];task.arguments=arguments;
    task.standardOutput=output;task.standardError=output;
    NSError *error=nil;assert([task launchAndReturnError:&error]);return task;
}
int main(int argc, const char *argv[]) { @autoreleasepool {
    if(argc==3) {
        int lock=RedAcquireInstanceLock([NSString stringWithUTF8String:argv[2]],NULL);
        if(lock<0) return 3;
        if(strcmp(argv[1],"--lock")==0) {close(lock);return 0;}
        __attribute__((objc_precise_lifetime)) RedTerminationSignals *signals=[[RedTerminationSignals alloc] initWithHandler:^{
            assert(NSThread.isMainThread);close(lock);puts("cleaned up");fflush(stdout);exit(0);
        }];
        (void)signals;
        puts("ready");fflush(stdout);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(4);});
        CFRunLoopRun();return 5;
    }
    NSError *error=nil;
    RedLaunchOptions *options=[RedLaunchOptions parse:@[@"--config",@"/tmp/space in path.json",@"--settings",@"--reset=false",@"--diagnose"] error:&error];
    assert(options && !error && options.diagnose && options.showSettings && !options.reset && [options.configPath isEqual:@"/tmp/space in path.json"]);
    options=[RedLaunchOptions parse:@[@"-config=relative.json",@"-settings=false",@"-reset"] error:NULL];
    assert(options.reset && !options.showSettings && [options.configPath isEqual:@"relative.json"]);
    assert([RedLaunchOptions parse:@[@"--help"] error:NULL].help);
    assert([RedLaunchOptions parse:@[] error:NULL]);
    for(NSArray *args in @[@[@"--config"],@[@"--unknown"],@[@"--reset=maybe"]]) {
        error=nil;assert(![RedLaunchOptions parse:args error:&error] && error.localizedDescription.length);
    }
    NSString *executable=[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:[NSString stringWithUTF8String:argv[0]]];
    NSString *directory=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    int lock=RedAcquireInstanceLock(directory,&error);assert(lock>=0);
    NSTask *contender=Launch(executable,@[@"--lock",directory],[NSPipe pipe]);
    [contender waitUntilExit];assert(contender.terminationStatus==3);
    close(lock);
    contender=Launch(executable,@[@"--lock",directory],[NSPipe pipe]);
    [contender waitUntilExit];assert(contender.terminationStatus==0);
    for(NSNumber *signalNumber in @[@SIGINT,@SIGTERM,@SIGHUP]) {
        NSPipe *output=[NSPipe pipe];
        NSTask *child=Launch(executable,@[@"--signal",directory],output);
        NSData *ready=[output.fileHandleForReading readDataOfLength:6];
        assert([[[NSString alloc] initWithData:ready encoding:NSUTF8StringEncoding] isEqual:@"ready\n"]);
        assert(kill(child.processIdentifier,signalNumber.intValue)==0);
        [child waitUntilExit];assert(child.terminationReason==NSTaskTerminationReasonExit && child.terminationStatus==0);
        NSString *result=[[NSString alloc] initWithData:[output.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding];
        assert([result containsString:@"cleaned up"]);
        lock=RedAcquireInstanceLock(directory,NULL);assert(lock>=0);close(lock);
    }
    assert([NSFileManager.defaultManager removeItemAtPath:directory error:NULL]);
    puts("Native runtime: CLI parsing, cross-process instance lock, SIGINT/SIGTERM/SIGHUP main-thread cleanup and lock release passed.");
}return 0;}
