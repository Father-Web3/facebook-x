// Facebook X: the notification extension. Made by Father Lab.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// Facebook also notifies you about Messenger messages. With "Hide Messenger notifications" on,
// those pushes are handed back silently (no sound, no banner, lowest relevance) and removed a
// moment later, and any extra notification Facebook's extension posts for the same message is
// skipped. Only the App Store Facebook may drop a push outright (Apple's notification-filtering
// permission), so this is the nearest a re-signed app gets.
//
// A push counts as a Messenger message when Facebook's own Messenger plugin starts to work on it
// (FBMessagingArmadilloNSEPlugin...), or when its category or links clearly belong to Messenger.
// Every push's shape (category, key names, link hosts; no text) is logged so the rules can be
// checked against real pushes.
#import <UserNotifications/UserNotifications.h>
#import <os/lock.h>
#import "FLHook.h"
#import "FLLog.h"
#import "FLSettings.h"
#import "FLSideload.h"
#import "../facebookx/FBXTweak.h"

static IMP FBXOrigDidReceive;
static IMP FBXOrigAddRequest;
static IMP FBXOrigArmadilloProcessor;
static IMP FBXOrigLabyrinthProcessor;

@interface FBXPush : NSObject
@property (nonatomic, strong) UNNotificationRequest *request;
@property (nonatomic, copy) NSString *messengerReason;   // nil: not a Messenger message (so far)
@property (nonatomic) BOOL finished;
@end

@implementation FBXPush
@end

static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static FBXPush *gCurrent;

static FBXPush *FBXCurrentPush(void) {
    os_unfair_lock_lock(&gLock);
    FBXPush *push = gCurrent.finished ? nil : gCurrent;
    os_unfair_lock_unlock(&gLock);
    return push;
}

static void FBXMarkMessenger(NSString *reason) {
    os_unfair_lock_lock(&gLock);
    if (gCurrent && !gCurrent.finished && !gCurrent.messengerReason) gCurrent.messengerReason = reason;
    os_unfair_lock_unlock(&gLock);
}

#pragma mark - Recognising Messenger pushes

static void FBXCollectStrings(id value, NSInteger depth, NSMutableArray<NSString *> *out) {
    if (depth > 4 || out.count > 200) return;
    if ([value isKindOfClass:NSString.class]) {
        [out addObject:value];
    } else if ([value isKindOfClass:NSDictionary.class]) {
        for (id item in [value allValues]) FBXCollectStrings(item, depth + 1, out);
    } else if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) FBXCollectStrings(item, depth + 1, out);
    }
}

/// A reason when the push itself clearly belongs to Messenger, else nil.
static NSString *FBXMessengerReason(UNNotificationContent *content) {
    NSString *category = content.categoryIdentifier.lowercaseString ?: @"";
    for (NSString *word in @[ @"msg", @"messenger", @"orca" ]) {
        if ([category containsString:word]) return [@"category " stringByAppendingString:content.categoryIdentifier];
    }
    NSMutableArray<NSString *> *strings = [NSMutableArray array];
    FBXCollectStrings(content.userInfo, 0, strings);
    for (NSString *text in strings) {
        NSString *lower = text.lowercaseString;
        if ([lower hasPrefix:@"fb-messenger"] || [lower hasPrefix:@"fb://messaging"] || [lower hasPrefix:@"fb://messenger"] ||
            [lower containsString:@"facebook.com/messages/"] || [lower containsString:@"messenger.com/t/"]) {
            return @"a Messenger link";
        }
    }
    return nil;
}

/// For the log: category, top-level key names and the hosts of any links. No text.
static NSString *FBXShape(UNNotificationContent *content) {
    NSMutableArray<NSString *> *strings = [NSMutableArray array];
    FBXCollectStrings(content.userInfo, 0, strings);
    NSMutableOrderedSet<NSString *> *links = [NSMutableOrderedSet orderedSet];
    for (NSString *text in strings) {
        NSURL *url = [text containsString:@"://"] ? [NSURL URLWithString:text] : nil;
        if (url.scheme.length) [links addObject:[NSString stringWithFormat:@"%@://%@", url.scheme, url.host ?: @""]];
        if (links.count >= 4) break;
    }
    NSArray *keys = [[content.userInfo.allKeys filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id key, NSDictionary *b) {
        return [key isKindOfClass:NSString.class];
    }]] sortedArrayUsingSelector:@selector(compare:)];
    if (keys.count > 12) keys = [keys subarrayWithRange:NSMakeRange(0, 12)];
    return [NSString stringWithFormat:@"category %@, keys [%@]%@%@, title %lu, body %lu chars",
            content.categoryIdentifier.length ? content.categoryIdentifier : @"none", [keys componentsJoinedByString:@","],
            links.count ? @", links " : @"", links.count ? [links.array componentsJoinedByString:@" "] : @"",
            (unsigned long)content.title.length, (unsigned long)content.body.length];
}

#pragma mark - Handing pushes back

static void FBXRemoveIfQuiet(NSString *identifier) {
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *delivered) {
        for (UNNotification *note in delivered) {
            if ([note.request.identifier isEqualToString:identifier] && [note.request.content.userInfo[FBXQuietKey] boolValue]) {
                [center removeDeliveredNotificationsWithIdentifiers:@[ identifier ]];
                return;
            }
        }
    }];
}

/// Placeholders a previous run couldn't remove before iOS suspended the extension.
static void FBXSweepQuiet(void) {
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *delivered) {
        NSMutableArray<NSString *> *identifiers = [NSMutableArray array];
        for (UNNotification *note in delivered) {
            if ([note.request.content.userInfo[FBXQuietKey] boolValue]) [identifiers addObject:note.request.identifier];
        }
        if (identifiers.count) {
            [center removeDeliveredNotificationsWithIdentifiers:identifiers];
            FLLog(@"swept %lu leftover hidden push(es)", (unsigned long)identifiers.count);
        }
    }];
}

static BOOL FBXIsEmpty(UNNotificationContent *content) {
    return !content || (!content.title.length && !content.subtitle.length && !content.body.length && !content.attachments.count);
}

/// Empty content is Facebook asking iOS to drop the push, which only works for the App Store
/// app, so the silent copy starts from the push itself then.
static void FBXHandBackQuietly(UNNotificationRequest *push, UNNotificationContent *content, void (^handler)(UNNotificationContent *)) {
    UNMutableNotificationContent *quiet = [(FBXIsEmpty(content) ? push.content : content) mutableCopy];
    quiet.sound = nil;
    quiet.badge = nil;
    if (@available(iOS 15.0, *)) {
        quiet.interruptionLevel = UNNotificationInterruptionLevelPassive;
        quiet.relevanceScore = 0;
    }
    NSMutableDictionary *info = [quiet.userInfo mutableCopy] ?: [NSMutableDictionary dictionary];
    info[FBXQuietKey] = @YES;
    quiet.userInfo = info;
    handler(quiet);
    NSString *identifier = push.identifier;
    for (NSNumber *delay in @[ @0.2, @0.6, @1.5, @4.0 ]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            FBXRemoveIfQuiet(identifier);
        });
    }
}

static void FBXFinish(FBXPush *push, UNNotificationContent *content, void (^handler)(UNNotificationContent *)) {
    os_unfair_lock_lock(&gLock);
    BOOL already = push.finished;
    push.finished = YES;
    NSString *reason = push.messengerReason;
    os_unfair_lock_unlock(&gLock);
    if (already) return;
    if (!reason && content) reason = FBXMessengerReason(content);
    if (reason && FLSettingBool(FBXSettingHideMessengerNotifications, YES)) {
        FLLog(@"push (%@): Messenger message (%@), hidden", FBXShape(push.request.content), reason);
        FBXHandBackQuietly(push.request, content, handler);
        return;
    }
    FLLog(@"push (%@): %@", FBXShape(push.request.content), reason ? @"Messenger message, shown (switch off)" : @"shown");
    handler(content);
}

#pragma mark - Hooks

static void FBXDidReceive(UNNotificationServiceExtension *self, SEL _cmd, UNNotificationRequest *request,
                          void (^handler)(UNNotificationContent *)) {
    void (*original)(id, SEL, id, id) = (void (*)(id, SEL, id, id))FBXOrigDidReceive;
    FBXSweepQuiet();
    FBXPush *push = [FBXPush new];
    push.request = request;
    push.messengerReason = FBXMessengerReason(request.content);
    os_unfair_lock_lock(&gLock);
    gCurrent = push;
    os_unfair_lock_unlock(&gLock);
    original(self, _cmd, request, ^(UNNotificationContent *content) {
        FBXFinish(push, content, handler);
    });
}

/// Extra notifications Facebook's extension posts while it works on a Messenger push.
static void FBXAddRequest(UNUserNotificationCenter *self, SEL _cmd, UNNotificationRequest *request,
                          void (^completion)(NSError *)) {
    FBXPush *push = FBXCurrentPush();
    NSString *reason = push.messengerReason ?: FBXMessengerReason(request.content);
    if (reason && FLSettingBool(FBXSettingHideMessengerNotifications, YES)) {
        FLLog(@"skipped an extra notification for a Messenger message (%@)", reason);
        if (completion) completion(nil);
        return;
    }
    ((void (*)(id, SEL, id, id))FBXOrigAddRequest)(self, _cmd, request, completion);
}

static id FBXArmadilloProcessor(id self, SEL _cmd, id session, double limit, id userInfo) {
    FBXMarkMessenger(@"Facebook's Messenger plugin");
    return ((id (*)(id, SEL, id, double, id))FBXOrigArmadilloProcessor)(self, _cmd, session, limit, userInfo);
}

static id FBXLabyrinthProcessor(id self, SEL _cmd, id mailbox, id userId, id userInfo, id completion) {
    FBXMarkMessenger(@"Facebook's Messenger plugin");
    return ((id (*)(id, SEL, id, id, id, id))FBXOrigLabyrinthProcessor)(self, _cmd, mailbox, userId, userInfo, completion);
}

__attribute__((constructor)) static void FBXNotifyStart(void) {
    @autoreleasepool {
        FLLogSetName(@"notify");
        if (!FLInAppExtension()) {
            FLLog(@"notification helper was loaded into the app; it only works in the notification extension, so it stays off");
            return;
        }
        FLSideloadStart();
        BOOL service = FLHookMethod(@"FBNotificationService", @selector(didReceiveNotificationRequest:withContentHandler:),
                                    (IMP)FBXDidReceive, &FBXOrigDidReceive);
        FLHookInstanceMethod(UNUserNotificationCenter.class, @selector(addNotificationRequest:withCompletionHandler:),
                             (IMP)FBXAddRequest, &FBXOrigAddRequest);
        BOOL plugin = FLHookMethod(@"FBMessagingArmadilloNSEPluginNotificationProcessor",
                                   NSSelectorFromString(@"initWithUserSession:runtimeLimitInSeconds:userInfo:"),
                                   (IMP)FBXArmadilloProcessor, &FBXOrigArmadilloProcessor);
        FLHookMethod(@"FBMessagingArmadilloNSEPluginLabyrinthProcessor", NSSelectorFromString(@"initWithMailbox:userId:userInfo:completion:"),
                     (IMP)FBXLabyrinthProcessor, &FBXOrigLabyrinthProcessor);
        FLLog(@"Facebook X %@ notification extension started (service hook %@, Messenger plugin hook %@)", FBXVersion,
              service ? @"on" : @"MISSING", plugin ? @"on" : @"missing");
    }
}
