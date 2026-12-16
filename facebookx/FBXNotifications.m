// Facebook X: notifications, in the app itself.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// The notification extension hides Messenger pushes by handing them back silently and removing
// them a moment later. If iOS suspends it before it can, the silent copies are cleared here when
// Facebook opens or goes to the background.
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <stdatomic.h>
#import "FLLog.h"
#import "FBXTweak.h"

static atomic_long gCleared;

static void FBXClearQuiet(NSString *when) {
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *delivered) {
        NSMutableArray<NSString *> *identifiers = [NSMutableArray array];
        for (UNNotification *note in delivered) {
            if ([note.request.content.userInfo[FBXQuietKey] boolValue]) [identifiers addObject:note.request.identifier];
        }
        if (!identifiers.count) return;
        [center removeDeliveredNotificationsWithIdentifiers:identifiers];
        atomic_fetch_add(&gCleared, (long)identifiers.count);
        FLLog(@"notifications: cleared %lu hidden Messenger push(es) %@", (unsigned long)identifiers.count, when);
    }];
}

void FBXNotificationsStart(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        FBXClearQuiet(@"when Facebook opened");
    }];
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        FBXClearQuiet(@"when Facebook went to the background");
    }];
}

NSString *FBXNotificationsReport(void) {
    return [NSString stringWithFormat:@"Hidden Messenger pushes cleared by the app: %ld\n", atomic_load(&gCleared)];
}
