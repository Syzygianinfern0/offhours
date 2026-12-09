#!/bin/bash
# Build the release zip from the last commit (not the working tree): a universal Offhours.app
# plus install.sh and uninstall.sh. Output: dist/Offhours.zip and its SHA-256.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
TMP="$(mktemp -d)"
WT="$TMP/src"
git worktree add -q --detach "$WT" HEAD
trap 'git -C "$ROOT" worktree remove --force "$WT"; rm -rf "$TMP"' EXIT
cd "$WT"
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/Offhours"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
STAGE="$TMP/Offhours"
APP="$STAGE/Offhours.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Offhours"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null
cp scripts/install.sh scripts/uninstall.sh "$STAGE/"
mkdir -p "$ROOT/dist"
rm -f "$ROOT/dist/Offhours.zip"
(cd "$TMP" && ditto -c -k --keepParent Offhours "$ROOT/dist/Offhours.zip")
(cd "$ROOT/dist" && shasum -a 256 Offhours.zip > Offhours.zip.sha256)
echo "Built dist/Offhours.zip (version $VERSION, commit $(git rev-parse --short HEAD))"
