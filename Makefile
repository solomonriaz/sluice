.PHONY: test generate build dmg verify clean open

APP_NAME := Sluice
DERIVED_DATA := build/DerivedData
APP_PATH := $(DERIVED_DATA)/Build/Products/Release/$(APP_NAME).app
DMG_ROOT := dist/dmg-root
DMG_PATH := dist/$(APP_NAME)-macOS.dmg

test:
	swift test

generate:
	xcodegen generate

build: generate
	xcodebuild \
		-project $(APP_NAME).xcodeproj \
		-scheme $(APP_NAME) \
		-configuration Release \
		-derivedDataPath $(DERIVED_DATA) \
		ARCHS="arm64 x86_64" \
		ONLY_ACTIVE_ARCH=NO \
		CODE_SIGN_IDENTITY="-" \
		CODE_SIGNING_ALLOWED=YES \
		build

verify: build
	codesign --verify --deep --strict --verbose=2 "$(APP_PATH)"
	lipo -info "$(APP_PATH)/Contents/MacOS/$(APP_NAME)"

dmg: verify
	rm -rf $(DMG_ROOT) $(DMG_PATH)
	mkdir -p $(DMG_ROOT)
	cp -R "$(APP_PATH)" "$(DMG_ROOT)/"
	ln -s /Applications "$(DMG_ROOT)/Applications"
	hdiutil create -volname "$(APP_NAME)" -srcfolder "$(DMG_ROOT)" -ov -format UDZO "$(DMG_PATH)"
	rm -rf $(DMG_ROOT)
	@echo "Created $(DMG_PATH)"

open: build
	open "$(APP_PATH)"

clean:
	rm -rf .build build dist $(APP_NAME).xcodeproj
