# Makefile for vidrio

APP_NAME = vidrio
EXECUTABLE = Vidrio
RELEASE_BUILD_FLAGS = -c release
BUILD_DIR = $(shell swift build $(RELEASE_BUILD_FLAGS) --show-bin-path 2>/dev/null)
APP_BUNDLE = $(APP_NAME).app
PLIST = Info.plist
ICON = icon.icns

# A stable signing identity keeps macOS privacy grants across rebuilds; ad-hoc ("-") signing
# changes on every build. `find-identity -v` also lists revoked certificates, so filter them.
# `make SIGN_IDENTITY=-` forces ad-hoc.
IDENTITIES = security find-identity -v -p codesigning 2>/dev/null | grep -v CSSMERR_TP_CERT_REVOKED
SIGN_IDENTITY ?= $(shell $(IDENTITIES) | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"')
ifeq ($(strip $(SIGN_IDENTITY)),)
SIGN_IDENTITY := $(shell $(IDENTITIES) | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"')
endif
ifeq ($(strip $(SIGN_IDENTITY)),)
SIGN_IDENTITY := -
endif

all: build

build:
	swift build

run: build
	./.build/debug/$(EXECUTABLE)

test:
	swift test

clean:
	swift package clean
	rm -rf $(APP_BUNDLE)

release:
	swift build $(RELEASE_BUILD_FLAGS)

bundle: release
	rm -rf $(APP_BUNDLE)
	mkdir -p $(APP_BUNDLE)/Contents/MacOS
	mkdir -p $(APP_BUNDLE)/Contents/Resources
	cp $(BUILD_DIR)/$(EXECUTABLE) $(APP_BUNDLE)/Contents/MacOS/$(EXECUTABLE)
	cp $(ICON) $(APP_BUNDLE)/Contents/Resources/AppIcon.icns
	cp $(PLIST) $(APP_BUNDLE)/Contents/Info.plist
	codesign --force -s "$(SIGN_IDENTITY)" $(APP_BUNDLE)
	codesign --verify --deep --strict $(APP_BUNDLE)
	@echo "App bundle signed ($(SIGN_IDENTITY)) at $(APP_BUNDLE)"

# Build from the current checkout and replace the installed app. Quit vidrio first.
install: bundle
	rm -rf /Applications/$(APP_BUNDLE)
	ditto $(APP_BUNDLE) /Applications/$(APP_BUNDLE)
	rm -rf $(APP_BUNDLE)

# Pull the latest version from the repository and install it.
update:
	git pull --ff-only
	git submodule update --init
	$(MAKE) install
