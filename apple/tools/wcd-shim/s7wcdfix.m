// Spike S7 (throwaway): s7wcdfix.dylib, loaded into wcd (the WatchConnectivity
// daemon) of the paired iPhone and watch simulators by run-s7.sh, through
// `simctl spawn <dev> launchctl setenv DYLD_INSERT_LIBRARIES` and a restart of
// wcd. run-s7.sh removes the variable and restarts wcd again at the end.
//
// Why: in a simulator, IDS sends a transferUserInfo / transferFile payload as a
// resource, but the receiving IDS.framework hands it to the service delegate
// as a message (-service:account:incomingMessage:fromID:context:, with the
// staged file's path under "ids-message-resource-transfer-url"). wcd's
// delegate (WatchConnectivityDaemon) implements only
// -service:account:incomingResourceAtURL:metadata:fromID:context:, so IDS
// skips it and the transfer vanishes without a log line on the receiver,
// while the sender reports success. Found and described by SimRun
// (github.com/unixzii/SimRun, docs/pairing.md, "WatchConnectivity"); this is
// an independent minimal version of that idea: add the message method and
// pass a resource on to the resource method.
//
// In every process other than wcd this does nothing (the variable is set for
// the whole simulator while run-s7.sh runs).
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/log.h>
#include <stdlib.h>
#include <string.h>

static os_log_t S7Log(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("io.github.rrivaden.spike.s7wcdfix", "fix"); });
    return log;
}

static BOOL S7Install(int attempt) {
    Class cls = objc_getClass("WatchConnectivityDaemon");
    SEL resourceSel = sel_registerName("service:account:incomingResourceAtURL:metadata:fromID:context:");
    SEL messageSel = sel_registerName("service:account:incomingMessage:fromID:context:");
    if (cls == Nil) {
        os_log(S7Log(), "S7FIX loaded pid=%d attempt=%d: no WatchConnectivityDaemon class yet", getpid(), attempt);
        return NO;
    }
    BOOL hasResource = class_getInstanceMethod(cls, resourceSel) != NULL;
    BOOL hadMessage = class_getInstanceMethod(cls, messageSel) != NULL;
    BOOL added = NO;
    if (hasResource && !hadMessage) {
        added = class_addMethod(cls, messageSel,
            imp_implementationWithBlock(^(id daemon, id service, id account, id message, NSString *fromID, id context) {
                NSDictionary *dict = [message isKindOfClass:NSDictionary.class] ? message : nil;
                id path = dict[@"ids-message-resource-transfer-url"];
                if (![path isKindOfClass:NSString.class]) {
                    os_log(S7Log(), "S7FIX message without resource keys=%{public}@",
                           [[dict allKeys] componentsJoinedByString:@","] ?: @"-");
                    return;
                }
                id metadata = dict[@"ids-message-resource-transfer-metadata"];
                os_log(S7Log(), "S7FIX forwarding resource from=%{public}@ path=%{public}@", fromID ?: @"-", path);
                ((void (*)(id, SEL, id, id, id, id, id, id))objc_msgSend)(
                    daemon, resourceSel, service, account, [NSURL fileURLWithPath:path], metadata, fromID, context);
                // IDS's staging directory (<TMPDIR>/<UUID>/); its own resource path would remove it.
                [NSFileManager.defaultManager removeItemAtPath:[path stringByDeletingLastPathComponent] error:nil];
            }),
            "v@:@@@@@");
    }
    os_log(S7Log(), "S7FIX loaded pid=%d attempt=%d resource_method=%d had_message_method=%d added=%d",
           getpid(), attempt, hasResource, hadMessage, added);
    return YES;
}

static void S7Retry(int attempt) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!S7Install(attempt) && attempt < 40) {
            S7Retry(attempt + 1);
        }
    });
}

__attribute__((constructor)) static void S7WcdFixInit(void) {
    const char *name = getprogname();
    if (name == NULL || strcmp(name, "wcd") != 0) {
        return;
    }
    // The class is normally in wcd's own image (already mapped here); if not, retry on the main queue.
    if (!S7Install(0)) {
        S7Retry(1);
    }
}
