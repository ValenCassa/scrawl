#!/bin/bash
# Builds Scrawl.app into ./build
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/Scrawl.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Scrawl" "$APP/Contents/MacOS/Scrawl"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Fonts/* "$APP/Contents/Resources/"
cp Resources/AppIcon.icns Resources/Art/scribble.png "$APP/Contents/Resources/"

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"
