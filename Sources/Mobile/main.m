// SPDX-License-Identifier: MPL-2.0
#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

@protocol MobileEntry
+ (void)launch;
@end

static NSString *runtimeName(void) {
#if DEBUG && TARGET_OS_SIMULATOR
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--compact-interface"]) {
        return @"KaterCompact";
    }
#endif
    if (@available(iOS 26, *)) {
        return @"KaterModern";
    }
    return @"KaterCompact";
}

// Do not link the two SwiftUI applications into the launcher. Each has
// its own availability requirements and must initialise only when selected.
int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *name = runtimeName();
        NSURL *url = [NSBundle.mainBundle.privateFrameworksURL
            URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"framework"]];
        NSBundle *runtime = [NSBundle bundleWithURL:url];
        NSError *error = nil;
        if (![runtime loadAndReturnError:&error]) {
            NSLog(@"Kater could not load %@ (%@ %ld)", name, error.domain, (long)error.code);
            return EXIT_FAILURE;
        }
        Class entry = NSClassFromString([name stringByAppendingString:@".MobileEntry"]);
        if (![entry respondsToSelector:@selector(launch)]) {
            NSLog(@"Kater could not load its bundled %@ interface", name);
            return EXIT_FAILURE;
        }
        [entry launch];
    }
    return EXIT_SUCCESS;
}
