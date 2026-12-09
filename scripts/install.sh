#!/bin/bash
# Install Offhours to ~/Applications and start it at login. launchd restarts it if it's quit or killed.
# From a release zip it installs the Offhours.app next to this script; from a checkout it builds first.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -d "$HERE/Offhours.app" ]; then
  APP="$HERE/Offhours.app"
else
  cd "$HERE/.."
  ./scripts/build.sh
  APP="$PWD/build/Offhours.app"
fi
LABEL=local.offhours
DEST="$HOME/Applications/Offhours.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$DEST"
cp -R "$APP" "$DEST"
# The app isn't notarized; a downloaded copy would be stopped by Gatekeeper when launchd starts it.
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key><array><string>$DEST/Contents/MacOS/Offhours</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>ThrottleInterval</key><integer>3</integer>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PL
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Offhours installed and running. Look for the moon icon in the menu bar."
