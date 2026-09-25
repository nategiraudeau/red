#pragma once
#import <Foundation/Foundation.h>

@interface RedLaunchOptions : NSObject
@property BOOL diagnose;
@property BOOL reset;
@property BOOL showSettings;
@property BOOL help;
@property (copy) NSString *configPath;
+ (instancetype)parse:(NSArray<NSString *> *)arguments error:(NSError **)error;
@end

// Caller owns the descriptor; closing it releases the per-user instance lock.
int RedAcquireInstanceLock(NSString *directory, NSError **error);

// Retain for the application's lifetime. Handlers always run on the main queue.
@interface RedTerminationSignals : NSObject
- (instancetype)initWithHandler:(dispatch_block_t)handler;
@end
