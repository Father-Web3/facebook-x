// Facebook X. Made by Father Lab.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <Foundation/Foundation.h>

#define FBXVersion @"2.0.1"

// Switches (shared with the notification extension).
#define FBXSettingHideAds @"hideAds"
#define FBXSettingHideSuggestions @"hideSuggestions"
#define FBXSettingHideMetaAI @"hideMetaAI"
#define FBXSettingHideMessengerNotifications @"hideMessengerNotifications"
#define FBXSettingOpenLinks @"openLinksAtPost"

// Marks a push that the notification extension handed back only to take it away again.
#define FBXQuietKey @"dev.fatherlab.quiet"

NS_ASSUME_NONNULL_BEGIN

void FBXFeedStart(void);
void FBXMetaAIStart(void);
void FBXLinksStart(void);
void FBXNotificationsStart(void);

NSString *FBXFeedReport(void);
NSString *FBXMetaAIReport(void);
NSString *FBXLinksReport(void);
NSString *FBXNotificationsReport(void);

NS_ASSUME_NONNULL_END
