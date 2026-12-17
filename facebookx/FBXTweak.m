// Facebook X. Made by Father Lab.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>
#import "FLLog.h"
#import "FLSettings.h"
#import "FLSideload.h"
#import "FBXTweak.h"

static NSString *FBXAppVersion(void) {
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    return [NSString stringWithFormat:@"%@ (%@)", info[@"CFBundleShortVersionString"] ?: @"?", info[@"CFBundleVersion"] ?: @"?"];
}

#pragma mark - Safe mode

// If Facebook X makes Facebook crash, it mustn't keep doing so. While Facebook is on screen a
// mark is kept in a file, and it's cleared when Facebook leaves the screen normally. A mark
// still there at launch means the last session ended in a crash. After two such crashes in a
// row the feed, Meta AI and link changes stay off (safe mode) until they're switched back on in
// settings. The sideload fix and the notification extension keep working.
static BOOL gSafeMode;

static NSURL *FBXGuardFile(void) {
    NSURL *library = [NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [library URLByAppendingPathComponent:@"FatherLab" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    return [folder URLByAppendingPathComponent:@"launch-guard.plist"];
}

static NSMutableDictionary *FBXGuardRead(void) {
    return [[NSDictionary dictionaryWithContentsOfURL:FBXGuardFile()] mutableCopy] ?: [NSMutableDictionary dictionary];
}

static void FBXGuardWrite(NSDictionary *guard) {
    [guard writeToURL:FBXGuardFile() atomically:YES];
}

static BOOL FBXCheckSafeMode(void) {
    NSMutableDictionary *guard = FBXGuardRead();
    NSInteger crashes = [guard[@"crashes"] integerValue];
    if ([guard[@"open"] boolValue]) {
        crashes += 1;
        FLLog(@"safe mode: the last session ended while Facebook was open (%ld in a row)", (long)crashes);
    }
    guard[@"open"] = @NO;
    guard[@"crashes"] = @(crashes);
    if (crashes >= 2 && ![guard[@"safeMode"] boolValue]) {
        guard[@"safeMode"] = @YES;
        FLLog(@"safe mode: on, after %ld crashes in a row", (long)crashes);
    }
    FBXGuardWrite(guard);
    return [guard[@"safeMode"] boolValue];
}

static void FBXWatchSessions(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        NSMutableDictionary *guard = FBXGuardRead();
        guard[@"open"] = @YES;
        FBXGuardWrite(guard);
    }];
    [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        NSMutableDictionary *guard = FBXGuardRead();
        guard[@"open"] = @NO;
        guard[@"crashes"] = @0;
        FBXGuardWrite(guard);
    }];
}

static void FBXLeaveSafeMode(void) {
    NSMutableDictionary *guard = FBXGuardRead();
    guard[@"safeMode"] = @NO;
    guard[@"crashes"] = @0;
    FBXGuardWrite(guard);
    FLLog(@"safe mode: switched off in settings; takes effect when Facebook is opened again");
}

#pragma mark - Diagnostics

static NSString *FBXDiagnostics(void) {
    NSMutableString *text = [NSMutableString string];
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss ZZZZ";
    [text appendFormat:@"Facebook X %@ diagnostics\nFacebook %@\n%@\nCreated %@\n", FBXVersion, FBXAppVersion(),
     FLDeviceDescription(), [formatter stringFromDate:[NSDate date]]];
    [text appendString:@"No post text, names, messages or links are included.\n\n"];
    [text appendFormat:@"Safe mode: %@\n\n== Settings ==\n", gSafeMode ? @"ON (feed, Meta AI and link changes are off)" : @"off"];
    for (NSString *key in @[ FBXSettingHideAds, FBXSettingHideSuggestions, FBXSettingPrivateStories, FBXSettingHideMetaAI,
                             FBXSettingHideMessengerNotifications, FBXSettingOpenLinks ]) {
        [text appendFormat:@"%@: %@\n", key, FLSettingBool(key, YES) ? @"on" : @"off"];
    }
    [text appendFormat:@"\n== Sideload fix (app) ==\n%@", FLSideloadReport()];
    [text appendFormat:@"\n== Feed ==\n%@", FBXFeedReport()];
    [text appendFormat:@"\n== Reels and videos ==\n%@", FBXReelsReport()];
    [text appendFormat:@"\n== Stories ==\n%@", FBXStoriesReport()];
    [text appendFormat:@"\n== Meta AI ==\n%@", FBXMetaAIReport()];
    [text appendFormat:@"\n== Links ==\n%@", FBXLinksReport()];
    [text appendFormat:@"\n== Notifications (app) ==\n%@", FBXNotificationsReport()];
    [text appendFormat:@"\n== App log ==\n%@", FLLogContents(@"app")];
    NSString *extension = FLLogContents(@"notify");
    [text appendFormat:@"\n== Notification extension log ==\n%@",
     extension.length ? extension : (FLSharedDirectory() ? @"empty so far\n" : @"not readable: the certificate gives no shared app group\n")];
    return text;
}

// A copy of the report is kept in Facebook's Documents folder, which the Files app shows under
// On My iPhone > Facebook X, so it can be read even when Facebook itself won't open.
static NSString *const FBXDiagnosticsFileName = @"Facebook X Diagnostics.txt";

static void FBXSaveDiagnosticsFile(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("dev.fatherlab.diagnostics-file", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(queue, ^{
        @autoreleasepool {
            FLSaveTextToDocuments(FBXDiagnostics(), FBXDiagnosticsFileName);
        }
    });
}

static void FBXDiagnosticsFileTick(void) {
    FBXSaveDiagnosticsFile();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(120 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        FBXDiagnosticsFileTick();
    });
}

static UIViewController *FBXMakeSettings(void) {
    NSMutableArray<FLSettingsRow *> *top = [NSMutableArray arrayWithObject:[FLSettingsRow infoRow:@"Version" value:^NSString *{
        return [NSString stringWithFormat:@"%@ · Facebook %@", FBXVersion,
                NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"?"];
    }]];
    NSString *topFooter = @"Press and hold the Menu tab (your profile picture) at the bottom right to open this screen. Holding anywhere with two fingers works too.";
    if (gSafeMode) {
        [top addObject:[FLSettingsRow infoRow:@"Safe mode" value:^NSString *{ return @"On"; }]];
        [top addObject:[FLSettingsRow actionRow:@"Turn features back on" action:^(UIViewController *controller, UIView *source) {
            FBXLeaveSafeMode();
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Features back on"
                                                                           message:@"Close Facebook from the app switcher and open it again."
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [controller presentViewController:alert animated:YES completion:nil];
        }]];
        topFooter = @"Facebook crashed twice in a row while open, so Facebook X turned off its feed, Reels, Meta AI and link changes. "
                    @"Please send the diagnostics report before turning them back on.\n\n"
                    @"Press and hold the Menu tab at the bottom right, or anywhere with two fingers, to open this screen.";
    }
    NSArray<FLSettingsSection *> *sections = @[
        [FLSettingsSection sectionWithTitle:nil footer:topFooter rows:top],
        [FLSettingsSection sectionWithTitle:@"Feed"
                                     footer:@"Ads are left out of the feed and from between Reels and videos. Suggestions such as People You May Know, Pages You May Like, Groups You Should Join and promotions are left out of the feed."
                                       rows:@[
            [FLSettingsRow switchRow:@"Hide ads" key:FBXSettingHideAds fallback:YES],
            [FLSettingsRow switchRow:@"Hide suggestions and promotions" key:FBXSettingHideSuggestions fallback:YES],
        ]],
        [FLSettingsSection sectionWithTitle:@"Stories"
                                     footer:@"Watching someone's story doesn't tell Facebook you saw it, so you aren't added to their viewer list. Stories you've watched can show as new again after Facebook reloads them."
                                       rows:@[ [FLSettingsRow switchRow:@"Watch stories privately" key:FBXSettingPrivateStories fallback:YES] ]],
        [FLSettingsSection sectionWithTitle:@"Meta AI"
                                     footer:@"Hides the floating Meta AI button, Meta AI in search, its pill and overlays on Reels and videos, and Meta AI cards in the feed."
                                       rows:@[ [FLSettingsRow switchRow:@"Hide Meta AI" key:FBXSettingHideMetaAI fallback:YES] ]],
        [FLSettingsSection sectionWithTitle:@"Notifications"
                                     footer:@"Messenger X already notifies you about messages, so Facebook X removes the same messages from Facebook's notifications."
                                       rows:@[ [FLSettingsRow switchRow:@"Hide Messenger notifications" key:FBXSettingHideMessengerNotifications fallback:YES] ]],
        [FLSettingsSection sectionWithTitle:@"Links"
                                     footer:@"Reels, posts and videos opened from Messenger X or another Meta app open at the post instead of on Home."
                                       rows:@[ [FLSettingsRow switchRow:@"Open links at the post" key:FBXSettingOpenLinks fallback:YES] ]],
        [FLSettingsSection sectionWithTitle:@"Sideload fix"
                                     footer:@"Keeps you logged in and lets the notification extension work after Feather re-signs Facebook."
                                       rows:@[
            [FLSettingsRow infoRow:@"Keychain" value:^NSString *{ return FLSideloadKeychainSummary(); }],
            [FLSettingsRow infoRow:@"App groups" value:^NSString *{ return FLSideloadAppGroupSummary(); }],
        ]],
        [FLSettingsSection sectionWithTitle:@"Diagnostics"
                                     footer:@"The report shows what Facebook X did. It contains no post text, names, messages or links. A copy is also kept in the Files app, under On My iPhone > Facebook X.\n\nFacebook X is made by Father Lab."
                                       rows:@[
            [FLSettingsRow actionRow:@"Share Diagnostics" action:^(UIViewController *controller, UIView *source) {
                NSDateFormatter *formatter = [NSDateFormatter new];
                formatter.dateFormat = @"yyyy-MM-dd-HHmm";
                NSString *name = [NSString stringWithFormat:@"FacebookX-diagnostics-%@.txt", [formatter stringFromDate:[NSDate date]]];
                FLShareText(FBXDiagnostics(), name, controller, source);
            }],
            [FLSettingsRow actionRow:@"Clear Diagnostics" action:^(UIViewController *controller, UIView *source) {
                FLLogClear();
                FLLog(@"diagnostics cleared");
            }],
        ]],
        FLSupportSection(@"Facebook X"),
    ];
    return [[FLSettingsViewController alloc] initWithTitle:@"Facebook X" sections:sections];
}

__attribute__((constructor)) static void FBXStart(void) {
    @autoreleasepool {
        FLLogSetName(@"app");
        if (FLInAppExtension()) {
            FLLog(@"Facebook X was loaded into an app extension; it only runs in the app, so it stays off there");
            return;
        }
        FLSideloadStart();
        gSafeMode = FBXCheckSafeMode();
        if (!gSafeMode) {
            FBXFeedStart();
            FBXReelsStart();
            FBXMetaAIStart();
            FBXLinksStart();
        } else {
            FLLog(@"safe mode is on: feed, Reels, Meta AI and link changes are off");
        }
        FBXStoriesStart(); // a privacy switch, so it isn't paused by safe mode
        FBXNotificationsStart();
        FBXWatchSessions();
        FLInstallSettingsGesture(^UIViewController *{
            return FBXMakeSettings();
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            FBXDiagnosticsFileTick();
        });
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            FBXSaveDiagnosticsFile();
        }];
        FLLog(@"Facebook X %@ started in Facebook %@", FBXVersion, FBXAppVersion());
    }
}
