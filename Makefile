TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = Walmart
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = wmnettype
wmnettype_FILES = wmnettype.m
wmnettype_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function -O2
wmnettype_FRAMEWORKS = Foundation CoreFoundation SystemConfiguration CoreTelephony Network
wmnettype_LIBRARIES = substrate

APPLICATION_NAME = SuperNet
SuperNet_FILES = app/main.m app/AppDelegate.m
SuperNet_RESOURCE_DIRS = app/Resources
SuperNet_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -O2
SuperNet_FRAMEWORKS = Foundation UIKit CFNetwork
SuperNet_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/application.mk
