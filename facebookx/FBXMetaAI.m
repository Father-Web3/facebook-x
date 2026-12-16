// Facebook X: hide Meta AI.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// Facebook asks a few of its own classes whether to show Meta AI: the floating button on the
// feed and in notifications (FBMetaAISavantRoutePolicy, FBMetaAISavantEligibility), the Meta AI
// pill on Reels, the Meta AI overlays on videos, and Meta AI in search (FBSearchMetaAiGating).
// With the switch on, each of them is answered "no". Meta AI cards in the feed are removed by
// the feed cleanup.
#import <os/lock.h>
#import "FLHook.h"
#import "FLLog.h"
#import "FLSettings.h"
#import "FBXTweak.h"

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSNumber *> *gAnswered;   // question -> times answered "no"
static NSMutableArray<NSString *> *gInstalled;

static BOOL FBXHideMetaAI(NSString *question) {
    if (!FLSettingBool(FBXSettingHideMetaAI, YES)) return NO;
    os_unfair_lock_lock(&gLock);
    NSInteger count = gAnswered[question].integerValue + 1;
    gAnswered[question] = @(count);
    os_unfair_lock_unlock(&gLock);
    if (count == 1) FLLog(@"Meta AI: answered no to %@", question);
    return YES;
}

// One object argument: eligibility, overlays and commentary checks.
#define FBX_ONE_ARG(name, label)                                                                \
    static IMP FBXOrig_##name;                                                                  \
    static BOOL FBXNew_##name(id self, SEL _cmd, id a) {                                        \
        if (FBXHideMetaAI(label)) return NO;                                                    \
        return ((BOOL (*)(id, SEL, id))FBXOrig_##name)(self, _cmd, a);                          \
    }

// Two object arguments: the Reels attribution pill.
#define FBX_TWO_ARGS(name, label)                                                               \
    static IMP FBXOrig_##name;                                                                  \
    static BOOL FBXNew_##name(id self, SEL _cmd, id a, id b) {                                  \
        if (FBXHideMetaAI(label)) return NO;                                                    \
        return ((BOOL (*)(id, SEL, id, id))FBXOrig_##name)(self, _cmd, a, b);                   \
    }

// Four BOOL arguments: the floating button's route policy.
#define FBX_FOUR_BOOLS(name, label)                                                             \
    static IMP FBXOrig_##name;                                                                  \
    static BOOL FBXNew_##name(id self, SEL _cmd, BOOL a, BOOL b, BOOL c, BOOL d) {              \
        if (FBXHideMetaAI(label)) return NO;                                                    \
        return ((BOOL (*)(id, SEL, BOOL, BOOL, BOOL, BOOL))FBXOrig_##name)(self, _cmd, a, b, c, d); \
    }

FBX_ONE_ARG(eligible, @"the assistant (eligibility)")
FBX_ONE_ARG(eligibleSavant, @"the assistant (eligibility for the floating button)")
FBX_FOUR_BOOLS(feedFab, @"the floating button on the feed")
FBX_FOUR_BOOLS(notificationsFab, @"the floating button in notifications")
FBX_TWO_ARGS(reelsPill, @"the Meta AI pill on Reels")
FBX_ONE_ARG(pillOverlay, @"the Meta AI pill on videos")
FBX_ONE_ARG(commentaryOverlay, @"the Meta AI commentary on videos")
FBX_ONE_ARG(pillCommentary, @"pill-only commentary")
FBX_ONE_ARG(voiceCommentary, @"voice commentary")
FBX_ONE_ARG(commentaryNux, @"the commentary introduction")

// Search: Meta AI's settings for search are read through this object.
static IMP FBXOrigSearchGetBool;
static BOOL FBXSearchGetBool(id self, SEL _cmd, uint64_t param, BOOL fallback) {
    if (FBXHideMetaAI(@"Meta AI in search")) return NO;
    return ((BOOL (*)(id, SEL, uint64_t, BOOL))FBXOrigSearchGetBool)(self, _cmd, param, fallback);
}

static void FBXHookClass(NSString *cls, NSString *selector, IMP replacement, IMP *original) {
    if (FLHookClassMethod(cls, NSSelectorFromString(selector), replacement, original)) {
        [gInstalled addObject:[NSString stringWithFormat:@"+[%@ %@]", cls, selector]];
    }
}

void FBXMetaAIStart(void) {
    gAnswered = [NSMutableDictionary dictionary];
    gInstalled = [NSMutableArray array];
    FBXHookClass(@"FBMetaAISavantEligibility", @"isEligibleWithUserSession:", (IMP)FBXNew_eligible, &FBXOrig_eligible);
    FBXHookClass(@"FBMetaAISavantEligibility", @"isEligibleForSavantWithUserSession:", (IMP)FBXNew_eligibleSavant,
                 &FBXOrig_eligibleSavant);
    FBXHookClass(@"FBMetaAISavantRoutePolicy",
                 @"shouldShowFeedFabWithPresenter:savantOwnsPresenterSurface:contentOverlayEnabled:voiceOverRunning:",
                 (IMP)FBXNew_feedFab, &FBXOrig_feedFab);
    FBXHookClass(@"FBMetaAISavantRoutePolicy",
                 @"shouldShowWithSelectedNotificationsTab:topViewControllerIsNotificationsSurface:allowSelectedTabFallback:eligible:",
                 (IMP)FBXNew_notificationsFab, &FBXOrig_notificationsFab);
    FBXHookClass(@"_TtC38FBShortsMetaAIAttributionPillComponent32FBShortsMetaAIAttributionHelpers",
                 @"shouldShowMetaAIAttributionWithFragment:toolbox:", (IMP)FBXNew_reelsPill, &FBXOrig_reelsPill);
    FBXHookClass(@"FBMetaAIPillMiniPlayerOverlayView", @"shouldRenderForSession:", (IMP)FBXNew_pillOverlay, &FBXOrig_pillOverlay);
    FBXHookClass(@"FBMetaAICommentaryMiniPlayerOverlayView", @"shouldRenderForSession:", (IMP)FBXNew_commentaryOverlay,
                 &FBXOrig_commentaryOverlay);
    FBXHookClass(@"FBMetaAICommentaryExperimentConfig", @"isPillOnlyCommentaryEnabledWithSession:", (IMP)FBXNew_pillCommentary,
                 &FBXOrig_pillCommentary);
    FBXHookClass(@"FBMetaAICommentaryExperimentConfig", @"isPillOnlyCommentaryVoiceSessionEnabledWithSession:",
                 (IMP)FBXNew_voiceCommentary, &FBXOrig_voiceCommentary);
    FBXHookClass(@"FBMetaAICommentaryExperimentConfig", @"isNuxAnimatedIllustrationEnabledWithSession:",
                 (IMP)FBXNew_commentaryNux, &FBXOrig_commentaryNux);
    if (FLHookMethod(@"FBSearchMetaAiGating", @selector(getBool:withDefault:), (IMP)FBXSearchGetBool, &FBXOrigSearchGetBool)) {
        [gInstalled addObject:@"-[FBSearchMetaAiGating getBool:withDefault:]"];
    }
    FLLog(@"Meta AI: %lu of 11 checks hooked", (unsigned long)gInstalled.count);
}

NSString *FBXMetaAIReport(void) {
    os_unfair_lock_lock(&gLock);
    NSDictionary *answered = [gAnswered copy];
    os_unfair_lock_unlock(&gLock);
    NSMutableString *out = [NSMutableString stringWithFormat:@"Checks hooked: %lu of 11\n", (unsigned long)gInstalled.count];
    [out appendString:@"Answered \"no\" since launch:\n"];
    if (!answered.count) [out appendString:@"  none yet\n"];
    for (NSString *question in [answered.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [out appendFormat:@"  %@ (x%@)\n", question, answered[question]];
    }
    return out;
}
