#import "bridge.h"
#import "runtime.h"
#include <unistd.h>

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSError *error=nil;
        NSArray *arguments=NSProcessInfo.processInfo.arguments;
        RedLaunchOptions *options=[RedLaunchOptions parse:[arguments subarrayWithRange:NSMakeRange(1,arguments.count-1)] error:&error];
        if (!options) {fprintf(stderr,"%s\n",error.localizedDescription.UTF8String);return 2;}
        if (options.help) {
            puts("Usage: Red [--settings] [--config PATH] [--diagnose] [--reset]\n"
                 "  --settings     Open the curve editor at launch\n"
                 "  --config PATH  Use an alternate settings file\n"
                 "  --diagnose     Inspect displays without changing colors\n"
                 "  --reset        Restore ColorSync colors (quit Red first)");
            return 0;
        }
        if (options.diagnose) return red_diagnose();
        NSString *support=[NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES) firstObject];
        if (!support) {fputs("Cannot locate Application Support.\n",stderr);return 1;}
        NSString *directory=[support stringByAppendingPathComponent:@"Red"];
        // Alternate settings never create a second filter owner for this user.
        int lock=RedAcquireInstanceLock(directory,&error);
        if (lock<0) {fprintf(stderr,"%s\n",error.localizedDescription.UTF8String);return 1;}
        if (options.reset) {red_reset();close(lock);return 0;}
        NSString *path=options.configPath.length ? options.configPath : [directory stringByAppendingPathComponent:@"settings.json"];
        RedSettingsStore *store=[[RedSettingsStore alloc] initWithPath:path];
        if (store.warning.length) fprintf(stderr,"%s\n",store.warning.UTF8String);
        __attribute__((objc_precise_lifetime)) RedTerminationSignals *signals=[[RedTerminationSignals alloc] initWithHandler:^{red_request_quit();}];
        (void)signals;
        red_run(store,options.showSettings || store.shouldOpenEditor);
        close(lock);
    }
    return 0;
}
