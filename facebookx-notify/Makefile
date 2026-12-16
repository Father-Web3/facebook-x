# Facebook X: the library loaded into Facebook's notification extension. Made by Father Lab.
# Copyright (C) 2026 Father Lab. SPDX-License-Identifier: GPL-3.0-only
TARGET := iphone:clang:16.5:15.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = FacebookXNotify
FacebookXNotify_FILES = FBXNotify.m \
	../shared/FLHook.m ../shared/FLLog.m ../shared/FLRebind.c ../shared/FLSideload.m ../shared/FLSettings.m
FacebookXNotify_CFLAGS = -fobjc-arc -I../shared -Wall -Wextra -Wno-unused-parameter -Werror
FacebookXNotify_FRAMEWORKS = Foundation UIKit Security UserNotifications
FacebookXNotify_LDFLAGS = -install_name @executable_path/FacebookXNotify.dylib
FacebookXNotify_INSTALL_PATH = /Library/FacebookX

include $(THEOS_MAKE_PATH)/library.mk
