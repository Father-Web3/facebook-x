# Facebook X: the library loaded into Facebook. Made by Father Lab.
# Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
TARGET := iphone:clang:16.5:15.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = FacebookX
FacebookX_FILES = FBXTweak.m FBXFeed.m FBXReels.m FBXStories.m FBXMetaAI.m FBXLinks.m FBXNotifications.m \
	../shared/FLHook.m ../shared/FLLog.m ../shared/FLRebind.c ../shared/FLSideload.m ../shared/FLSettings.m
FacebookX_CFLAGS = -fobjc-arc -I../shared -Wall -Wextra -Wno-unused-parameter -Werror
FacebookX_FRAMEWORKS = Foundation UIKit Security UserNotifications
FacebookX_LDFLAGS = -install_name @rpath/FacebookX.dylib
FacebookX_INSTALL_PATH = /Library/FacebookX

include $(THEOS_MAKE_PATH)/library.mk
