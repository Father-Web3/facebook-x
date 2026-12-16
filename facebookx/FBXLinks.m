// Facebook X: links from other apps open at the post.
// Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
//
// Messenger X sends Facebook links as fb://facewebmodal/f?href=<address>. Meta's own apps send
// signed links (fb-www-link-secure://...) that a re-signed Facebook can't verify, so they land
// on Home. Both are handed to Facebook as if the address had been opened as a universal link,
// which Facebook routes to the post, reel or video itself.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <stdatomic.h>
#import "FLHook.h"
#import "FLLog.h"
#import "FLSettings.h"
#import "FBXTweak.h"

static IMP FBXOrigOpenURL;
static atomic_long gOpened;
static atomic_long gFailed;

static NSString *FBXQueryValue(NSURL *url, NSString *name) {
    NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem *item in components.queryItems) {
        if ([item.name caseInsensitiveCompare:name] == NSOrderedSame && item.value.length) return item.value;
    }
    return nil;
}

static BOOL FBXIsFacebookHost(NSString *host) {
    host = host.lowercaseString;
    if (!host.length) return NO;
    for (NSString *domain in @[ @"facebook.com", @"fb.com", @"fb.watch", @"fb.me" ]) {
        if ([host isEqualToString:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
    }
    return NO;
}

static NSURL *FBXWebURL(NSString *text) {
    NSURL *url = text.length ? [NSURL URLWithString:text] : nil;
    NSString *scheme = url.scheme.lowercaseString;
    if (!([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) || !FBXIsFacebookHost(url.host)) return nil;
    return url;
}

/// The Facebook web address a link stands for, or nil when it isn't one of the links handled here.
static NSURL *FBXPostAddress(NSURL *url) {
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    if ([scheme isEqualToString:@"fb"] && [url.host.lowercaseString isEqualToString:@"facewebmodal"]) {
        return FBXWebURL(FBXQueryValue(url, @"href"));
    }
    if ([scheme isEqualToString:@"fb-www-link-secure"] || [scheme isEqualToString:@"fb-www-link"]) {
        NSString *appLinkData = FBXQueryValue(url, @"al_applink_data");
        if (appLinkData) {
            id json = [NSJSONSerialization JSONObjectWithData:[appLinkData dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            id target = [json isKindOfClass:NSDictionary.class] ? json[@"target_url"] : nil;
            NSURL *web = [target isKindOfClass:NSString.class] ? FBXWebURL(target) : nil;
            if (web) return web;
        }
        if (FBXIsFacebookHost(url.host)) {
            NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
            components.scheme = @"https";
            return FBXWebURL(components.URL.absoluteString);
        }
    }
    return nil;
}

/// For the log: the address's shape, with numbers and query values left out.
static NSString *FBXShape(NSURL *url) {
    NSString *path = url.path ?: @"";
    NSRegularExpression *digits = [NSRegularExpression regularExpressionWithPattern:@"[0-9]{3,}" options:0 error:nil];
    path = [digits stringByReplacingMatchesInString:path options:0 range:NSMakeRange(0, path.length) withTemplate:@"#"];
    return [NSString stringWithFormat:@"%@://%@%@", url.scheme, url.host ?: @"", path];
}

static BOOL FBXOpenURL(id self, SEL _cmd, UIApplication *app, NSURL *url, NSDictionary *options) {
    BOOL (*original)(id, SEL, id, id, id) = (BOOL (*)(id, SEL, id, id, id))FBXOrigOpenURL;
    NSURL *web = [url isKindOfClass:NSURL.class] && FLSettingBool(FBXSettingOpenLinks, YES) ? FBXPostAddress(url) : nil;
    SEL handOff = @selector(application:continueUserActivity:restorationHandler:);
    if (web && [self respondsToSelector:handOff]) {
        NSUserActivity *activity = [[NSUserActivity alloc] initWithActivityType:NSUserActivityTypeBrowsingWeb];
        activity.webpageURL = web;
        BOOL handled = ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(self, handOff, app, activity, ^(NSArray *items) {});
        FLLog(@"links: %@ -> %@ (%@)", url.scheme, FBXShape(web), handled ? @"opened" : @"Facebook didn't take it");
        if (handled) {
            atomic_fetch_add(&gOpened, 1);
            return YES;
        }
        atomic_fetch_add(&gFailed, 1);
    }
    return original(self, _cmd, app, url, options);
}

void FBXLinksStart(void) {
    BOOL hooked = FLHookMethod(@"FBBaseAppDelegate", @selector(application:openURL:options:), (IMP)FBXOpenURL, &FBXOrigOpenURL);
    FLLog(@"links: %@", hooked ? @"ready" : @"FBBaseAppDelegate not found, links are left alone");
}

NSString *FBXLinksReport(void) {
    return [NSString stringWithFormat:@"Opened at the post: %ld\nNot taken by Facebook (opened normally instead): %ld\n",
            atomic_load(&gOpened), atomic_load(&gFailed)];
}
