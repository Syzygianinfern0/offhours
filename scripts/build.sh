#!/bin/bash
# Build Offhours.app into ./build
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Offhours.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Offhours "$APP/Contents/MacOS/Offhours"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
