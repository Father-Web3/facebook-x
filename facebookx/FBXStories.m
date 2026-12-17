// Facebook X: watch stories without being added to the viewer list.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// When you watch a story, Facebook marks it watched on the phone (its ring turns grey) and then
// reports it to Facebook's servers, which is what puts you in the owner's viewer list. In
// FBSharedFramework (Facebook 588.1.0) every one of those reports goes out through one method:
//
//   -[FBSnacksUnifiedSeenStateMutator _attemptSendSeenStateAndHandleResponse:bucket:
//                                      bucketToStoryCardIdFilters:idempotenceToken:]
//
// Both of the mutator's entry points (markUnifiedThreadsAsSeenForBucket:bucket:idempotenceToken:
// and markUnifiedThreadsAsSeenForViewerSession:idempotenceToken:bucketToStoryCardIdFilters:) call
// it, and it builds and sends the GraphQL mutation (FBStoriesUnifiedThreadSeenStateMutationBuilder)
// through _markThreadsAsSeen:fromBucket:…:completion:. With "Watch stories privately" on, Facebook X
// makes that method do nothing, so the report never leaves the phone. The grey ring on the phone
// is a separate, local record (FBSnacksBucketSeenStateTracker) and isn't touched.
//
// FBSnacksBucketsSeenStateManager empties its list of watched stories as it hands them to the
// mutator (-_sendSeenThreadIDsWithBucket:session: calls removeAllObjects), so nothing piles up to
// be sent later if the switch is turned off again.
//
// This is a privacy switch, so it isn't paused by safe mode.
#import <objc/runtime.h>
#import <stdatomic.h>
#import <string.h>
#import "FLHook.h"
#import "FLLog.h"
#import "FLSettings.h"
#import "FBXTweak.h"

static IMP FBXOrigAttemptSend;
static atomic_long gKept; // story-seen reports kept on the phone
static atomic_long gSent; // story-seen reports sent because the switch was off
static NSString *gStatus = @"not started";

static void FBXAttemptSend(id self, SEL _cmd, id threads, id bucket, id cardFilters, id token) {
    if (FLSettingBool(FBXSettingPrivateStories, YES)) {
        if (atomic_fetch_add(&gKept, 1) == 0) FLLog(@"stories: first story-seen report kept on the phone");
        return;
    }
    atomic_fetch_add(&gSent, 1);
    ((void (*)(id, SEL, id, id, id, id))FBXOrigAttemptSend)(self, _cmd, threads, bucket, cardFilters, token);
}

void FBXStoriesStart(void) {
    NSString *className = @"FBSnacksUnifiedSeenStateMutator";
    SEL send = NSSelectorFromString(@"_attemptSendSeenStateAndHandleResponse:bucket:bucketToStoryCardIdFilters:idempotenceToken:");
    Class cls = NSClassFromString(className);
    Method method = cls ? class_getInstanceMethod(cls, send) : NULL;
    if (!method) {
        gStatus = @"MISSING (FBSnacksUnifiedSeenStateMutator's send method not found; story views are reported as usual)";
    } else if (strcmp(method_getTypeEncoding(method), "v48@0:8@16@24@32@40") != 0) {
        gStatus = [NSString stringWithFormat:@"MISSING (send method changed shape: %s; story views are reported as usual)",
                   method_getTypeEncoding(method)];
    } else if (FLHookMethod(className, send, (IMP)FBXAttemptSend, &FBXOrigAttemptSend)) {
        gStatus = @"on";
    } else {
        gStatus = @"MISSING (hook failed; story views are reported as usual)";
    }
    FLLog(@"stories: private watching %@", gStatus);
}

NSString *FBXStoriesReport(void) {
    return [NSString stringWithFormat:@"Hook: %@\n"
                                      @"Story-seen reports kept on the phone: %ld\n"
                                      @"Story-seen reports sent (switch off): %ld\n",
            gStatus, (long)atomic_load(&gKept), (long)atomic_load(&gSent)];
}
