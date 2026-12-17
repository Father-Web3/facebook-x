// Facebook X: ads between Reels and in video lists.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// Reels and the video lists get their items from Facebook's client-side ranking pools
// (FBCSRDataSourceModelPool). Before a pool hands out an item, it runs it past a list of
// validators, built from FBVideoHomeAdsValidatorConfig. One of them,
// FBVideoHomeCSRDisableAdsVendValidator, rejects every sponsored item: Facebook switches it on
// where ads must not be shown. Seen in FBSharedFramework (Facebook 588.1.0): the pool builder at
// 0xb50d44 asks -[FBVideoHomeAdsValidatorConfig enableAdsVendDisableValidator] and, when it's
// YES, adds +[FBVideoHomeCSRDisableAdsVendValidator newWithModelExtractor:] to the list; the
// validator returns 2 ("invalid") for items its signals mark as ads, and 0 otherwise.
//
// So with "Hide ads" on, Facebook X answers YES to that question. Rejected ads are skipped by
// Facebook's own code and the next organic Reel takes their place.
//
// The diagnostics count how often the validator was switched on, how many ads it held back, and
// how many Reels ad items Facebook still made (+[FBShortsViewerModelData adWithFragment:]), so a
// path this doesn't cover shows up in the report.
#import <objc/runtime.h>
#import <stdatomic.h>
#import "FLHook.h"
#import "FLLog.h"
#import "FLSettings.h"
#import "FBXTweak.h"

static IMP FBXOrigVendDisable;
static IMP FBXOrigValidate;
static IMP FBXOrigAdData;
static IMP FBXOrigAdsMidCardData;

static atomic_long gTurnedOn;      // pools built with the ad validator switched on by Facebook X
static atomic_long gHeldBack;      // ads the validator kept out
static atomic_long gAdItems;       // Reels ad items Facebook still made
static atomic_long gAdCards;       // Reels ad cards (several ads in one card) still made
static BOOL gHooked[4];

static BOOL FBXHideAdsOn(void) {
    return FLSettingBool(FBXSettingHideAds, YES);
}

static BOOL FBXVendDisable(id self, SEL _cmd) {
    BOOL facebook = ((BOOL (*)(id, SEL))FBXOrigVendDisable)(self, _cmd);
    if (facebook || !FBXHideAdsOn()) return facebook;
    if (atomic_fetch_add(&gTurnedOn, 1) == 0) FLLog(@"reels: Facebook's no-ads validator switched on for Reels and videos");
    return YES;
}

static NSUInteger FBXValidate(id self, SEL _cmd, id model, id state) {
    NSUInteger result = ((NSUInteger (*)(id, SEL, id, id))FBXOrigValidate)(self, _cmd, model, state);
    if (result != 0 && atomic_fetch_add(&gHeldBack, 1) == 0) FLLog(@"reels: first ad held back");
    return result;
}

static id FBXAdData(id self, SEL _cmd, id fragment) {
    if (atomic_fetch_add(&gAdItems, 1) == 0) FLLog(@"reels: Facebook made a Reels ad item");
    return ((id (*)(id, SEL, id))FBXOrigAdData)(self, _cmd, fragment);
}

static id FBXAdsMidCardData(id self, SEL _cmd, id fragment) {
    if (atomic_fetch_add(&gAdCards, 1) == 0) FLLog(@"reels: Facebook made a Reels ad card");
    return ((id (*)(id, SEL, id))FBXOrigAdsMidCardData)(self, _cmd, fragment);
}

void FBXReelsStart(void) {
    gHooked[0] = FLHookMethod(@"FBVideoHomeAdsValidatorConfig", NSSelectorFromString(@"enableAdsVendDisableValidator"),
                              (IMP)FBXVendDisable, &FBXOrigVendDisable);
    gHooked[1] = FLHookMethod(@"FBVideoHomeCSRDisableAdsVendValidator", NSSelectorFromString(@"validateModel:forCurrentState:"),
                              (IMP)FBXValidate, &FBXOrigValidate);
    gHooked[2] = FLHookClassMethod(@"FBShortsViewerModelData", NSSelectorFromString(@"adWithFragment:"),
                                   (IMP)FBXAdData, &FBXOrigAdData);
    gHooked[3] = FLHookClassMethod(@"FBShortsViewerModelData", NSSelectorFromString(@"adsMidCardWithFragment:"),
                                   (IMP)FBXAdsMidCardData, &FBXOrigAdsMidCardData);
    FLLog(@"reels: %@", gHooked[0] ? @"ad validator hook ready" : @"FBVideoHomeAdsValidatorConfig not found, Reels ads stay");
}

NSString *FBXReelsReport(void) {
    return [NSString stringWithFormat:@"Hooks: validator switch %@, validator %@, ad items %@, ad cards %@\n"
                                      @"Ad validator switched on by Facebook X: %ld\n"
                                      @"Ads held back: %ld\n"
                                      @"Reels ad items Facebook still made: %ld (ad cards: %ld)\n",
            gHooked[0] ? @"on" : @"MISSING", gHooked[1] ? @"on" : @"missing", gHooked[2] ? @"on" : @"missing",
            gHooked[3] ? @"on" : @"missing", (long)atomic_load(&gTurnedOn), (long)atomic_load(&gHeldBack),
            (long)atomic_load(&gAdItems), (long)atomic_load(&gAdCards)];
}
