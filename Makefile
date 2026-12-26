APP := build/Scrawl.app
INSTALL_DIR := $(HOME)/Applications
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)

.PHONY: app install run dev release publish icons clean

app:
	./scripts/bundle.sh

install: app
	mkdir -p "$(INSTALL_DIR)"
	-pkill -x Scrawl
	rm -rf "$(INSTALL_DIR)/Scrawl.app"
	cp -R "$(APP)" "$(INSTALL_DIR)/"
	open "$(INSTALL_DIR)/Scrawl.app"

run: app
	-pkill -x Scrawl
	open "$(APP)"

dev:
	swift run

# Zips the app for a GitHub release; install.sh downloads releases/latest/download/Scrawl.zip.
release: app
	rm -f build/Scrawl.zip
	ditto -c -k --keepParent "$(APP)" build/Scrawl.zip

publish: release
	gh release create "v$(VERSION)" build/Scrawl.zip --title "Scrawl $(VERSION)" --generate-notes

icons:
	swift scripts/make-icons.swift
	iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns

clean:
	rm -rf .build build
