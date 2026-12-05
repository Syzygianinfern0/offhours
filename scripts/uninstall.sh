#!/bin/bash
# Remove Offhours. Deliberately slow.
set -euo pipefail
LABEL=local.offhours
PHRASE="I am removing Offhours and I know why"
WAIT=180
echo "Uninstalling Offhours takes $WAIT seconds. Use the time to decide whether you really want to."
echo "Why are you uninstalling?"
read -r REASON
for ((i=WAIT; i>0; i--)); do printf "\r  %3ds " "$i"; sleep 1; done; echo
echo "Type exactly: $PHRASE"
read -r TYPED
if [ "$TYPED" != "$PHRASE" ]; then echo "Didn't match. Nothing removed."; exit 1; fi
DATA="$HOME/Library/Application Support/Offhours"
mkdir -p "$DATA"
printf '{"type":"event","event":"uninstall","note":%s,"at":"%s","id":"%s"}\n' \
  "$(printf '%s' "$REASON" | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))')" \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(uuidgen)" >> "$DATA/log.jsonl"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/Offhours.app"
echo "Removed. Your log is kept in: $DATA"
