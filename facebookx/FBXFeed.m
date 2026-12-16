// Facebook X: feed cleanup.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// Facebook draws each item of the feed with FBFeedUnitComponent, made by
// +newWithUnit:toolbox:granularVPVLogging:. Every item has a GraphQL type
// (SponsoredStoryFeedUnit, PeopleYouMayKnowFeedUnit, ...), and the component knows the item's
// feed category (SPONSORED for ads) and ad token.
//
// Facebook's Swift code stops the app if that method returns nothing, so a hidden item keeps
// its FBFeedUnitComponent, but the component's content (the _child every ComponentKit
// composite has) is swapped for an empty component of zero height. The item then takes up no
// space and none of its views are made.
//
// The diagnostics count every type and category seen, so items this doesn't catch yet can be
// found and added.
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <string.h>
#import "FLHook.h"
#import "FLLog.h"
#import "FLSettings.h"
#import "FBXTweak.h"

typedef NS_ENUM(NSInteger, FBXHide) { FBXHideNone, FBXHideAd, FBXHideSuggestion, FBXHideMetaAI };

static IMP FBXOrigNewWithUnit;

// What emptying a component needs: ComponentKit's base class, where a component keeps its view
// settings, and where a composite keeps its content.
static Class gComponentClass;
static Class gCompositeClass;
static ptrdiff_t gViewConfigurationOffset = -1;
static Ivar gChildIvar;
static SEL gNewWithViewSize;
static BOOL gCanEmpty;
static BOOL gEmptyFailedLogged;

// ComponentKit's RCComponentSize: six {type, value} pairs. Type 1 is points; 0 is "automatic"
// (as RCComponentSize::fromCGSize writes them).
typedef struct {
    int64_t type;
    double value;
} FBXDimension;
typedef struct {
    FBXDimension width, height, minWidth, minHeight, maxWidth, maxHeight;
} FBXComponentSize;
typedef id __attribute__((ns_returns_retained)) (*FBXNewWithViewSizeFn)(id, SEL, const void *, const FBXComponentSize *);

static void FBXPrepareEmptying(void) {
    gComponentClass = NSClassFromString(@"CKComponent");
    gCompositeClass = NSClassFromString(@"CKCompositeComponent");
    gNewWithViewSize = NSSelectorFromString(@"newWithView:size:");
    Ivar configuration = gComponentClass ? class_getInstanceVariable(gComponentClass, "_viewConfiguration") : NULL;
    gChildIvar = gCompositeClass ? class_getInstanceVariable(gCompositeClass, "_child") : NULL;
    Method maker = gComponentClass ? class_getClassMethod(gComponentClass, gNewWithViewSize) : NULL;
    const char *types = maker ? method_getTypeEncoding(maker) : NULL;
    if (!configuration || !gChildIvar || !types || !strstr(types, "RCComponentSize")) {
        FLLog(@"feed: ComponentKit isn't laid out as expected, items can't be hidden (component %d, config %d, child %d, maker %s)",
              gComponentClass != nil, configuration != NULL, gChildIvar != NULL, types ?: "none");
        return;
    }
    gViewConfigurationOffset = ivar_getOffset(configuration);
    gCanEmpty = YES;
}

/// Swaps the content of a feed item for an empty component of zero height.
static BOOL FBXEmpty(id component) {
    if (!gCanEmpty || ![component isKindOfClass:gCompositeClass]) return NO;
    FBXComponentSize size;
    memset(&size, 0, sizeof size);
    size.height = (FBXDimension){1, 0};
    size.maxHeight = (FBXDimension){1, 0};
    // The item's own view settings: a composite has the default, empty ones.
    const void *configuration = (const char *)(__bridge const void *)component + gViewConfigurationOffset;
    id empty = ((FBXNewWithViewSizeFn)objc_msgSend)(gComponentClass, gNewWithViewSize, configuration, &size);
    if (!empty) return NO;
    object_setIvarWithStrongDefault(component, gChildIvar, empty);
    return YES;
}
static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSNumber *> *gSeen;     // "type · category" -> count
static NSMutableDictionary<NSString *, NSNumber *> *gHidden;   // "why: type · category" -> count
static BOOL gCalled;

static id FBXCall(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static NSString *FBXText(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return nil;
}

/// "SponsoredStoryFeedUnit" for Facebook's GraphQL objects, else the class name.
static NSString *FBXTypeName(id object) {
    if (!object) return nil;
    NSString *name = FBXText(FBXCall(object, @"graphQLTypeName"));
    return name.length ? name : NSStringFromClass(object_getClass(object));
}

static BOOL FBXContainsAny(NSString *text, NSArray<NSString *> *words) {
    if (!text.length) return NO;
    for (NSString *word in words) {
        if ([text rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

static FBXHide FBXHideForType(NSString *type) {
    if (FBXContainsAny(type, @[ @"SponsoredStory", @"MultiAds", @"MonetizationAds" ])) return FBXHideAd;
    if (FBXContainsAny(type, @[ @"MetaAI" ])) return FBXHideMetaAI;
    if (FBXContainsAny(type, @[ @"YouMayKnow", @"YouMayLike", @"YouShouldJoin", @"PYML", @"QuickPromotion",
                                @"Upsell", @"ResearchPoll", @"GallerySurvey" ])) {
        return FBXHideSuggestion;
    }
    return FBXHideNone;
}

static BOOL FBXSwitchOn(FBXHide hide) {
    switch (hide) {
        case FBXHideAd: return FLSettingBool(FBXSettingHideAds, YES);
        case FBXHideSuggestion: return FLSettingBool(FBXSettingHideSuggestions, YES);
        case FBXHideMetaAI: return FLSettingBool(FBXSettingHideMetaAI, YES);
        case FBXHideNone: return NO;
    }
    return NO;
}

static void FBXCount(NSMutableDictionary<NSString *, NSNumber *> *table, NSString *key, NSString *logFormat) {
    os_unfair_lock_lock(&gLock);
    NSInteger count = table[key].integerValue + 1;
    if (table.count < 300 || table[key]) table[key] = @(count);
    os_unfair_lock_unlock(&gLock);
    if (count == 1 && logFormat) FLLog(logFormat, key);
}

static NSString *FBXWhy(FBXHide hide) {
    switch (hide) {
        case FBXHideAd: return @"ad";
        case FBXHideSuggestion: return @"suggestion";
        case FBXHideMetaAI: return @"Meta AI";
        case FBXHideNone: return @"";
    }
    return @"";
}

static id FBXNewWithUnit(id self, SEL _cmd, id unit, id toolbox, BOOL granular) {
    id (*original)(id, SEL, id, id, BOOL) = (id (*)(id, SEL, id, id, BOOL))FBXOrigNewWithUnit;
    id component = original(self, _cmd, unit, toolbox, granular);
    if (!gCalled) {
        gCalled = YES;
        FLLog(@"feed: Facebook is drawing feed items through the hooked component");
    }
    if (!component) return component;

    NSString *type = FBXTypeName(unit);
    NSString *category = FBXText(FBXCall(component, @"category"));
    NSString *adToken = FBXText(FBXCall(component, @"adToken"));
    NSString *shape = [NSString stringWithFormat:@"%@ · %@", type ?: @"?", category.length ? category : @"no category"];
    FBXCount(gSeen, shape, nil);

    FBXHide hide = FBXHideForType(type);
    if (hide == FBXHideNone && ([category rangeOfString:@"SPONSORED" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                                adToken.length)) {
        hide = FBXHideAd;
    }
    if (hide == FBXHideNone || !FBXSwitchOn(hide)) return component;
    if (FBXEmpty(component)) {
        FBXCount(gHidden, [NSString stringWithFormat:@"%@: %@", FBXWhy(hide), shape], @"feed: hid %@");
    } else if (!gEmptyFailedLogged) {
        gEmptyFailedLogged = YES;
        FLLog(@"feed: couldn't hide %@, left as is", shape);
    }
    return component;
}

void FBXFeedStart(void) {
    gSeen = [NSMutableDictionary dictionary];
    gHidden = [NSMutableDictionary dictionary];
    FBXPrepareEmptying();
    BOOL hooked = FLHookClassMethod(@"FBFeedUnitComponent", @selector(newWithUnit:toolbox:granularVPVLogging:),
                                   (IMP)FBXNewWithUnit, &FBXOrigNewWithUnit);
    FLLog(@"feed: %@", hooked ? @"cleanup ready" : @"FBFeedUnitComponent not found, feed cleanup is off");
}

static NSString *FBXTable(NSDictionary<NSString *, NSNumber *> *table, NSUInteger limit) {
    if (!table.count) return @"  none yet\n";
    NSArray *keys = [table keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [b compare:a];
    }];
    NSMutableString *out = [NSMutableString string];
    NSUInteger shown = 0;
    for (NSString *key in keys) {
        if (++shown > limit) {
            [out appendFormat:@"  ... and %lu more\n", (unsigned long)(keys.count - limit)];
            break;
        }
        [out appendFormat:@"  %@ (x%@)\n", key, table[key]];
    }
    return out;
}

NSString *FBXFeedReport(void) {
    os_unfair_lock_lock(&gLock);
    NSDictionary *seen = [gSeen copy], *hidden = [gHidden copy];
    os_unfair_lock_unlock(&gLock);
    return [NSString stringWithFormat:@"Feed items drawn since launch: %@\nHidden:\n%@Seen (type · category):\n%@",
            gCalled ? @"yes" : @"none yet", FBXTable(hidden, 40), FBXTable(seen, 60)];
}
