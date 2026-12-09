#!/bin/bash
# Download the latest Offhours release and install it:
#   bash <(curl -fsSL https://raw.githubusercontent.com/Syzygianinfern0/offhours/main/scripts/get.sh)
set -euo pipefail
BASE=https://github.com/Syzygianinfern0/offhours/releases/latest/download
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
curl -fsSL "$BASE/Offhours.zip" -o "$TMP/Offhours.zip"
curl -fsSL "$BASE/Offhours.zip.sha256" -o "$TMP/Offhours.zip.sha256"
(cd "$TMP" && shasum -a 256 -c Offhours.zip.sha256 >/dev/null) || { echo "Download didn't match its checksum. Nothing installed."; exit 1; }
ditto -x -k "$TMP/Offhours.zip" "$TMP"
"$TMP/Offhours/install.sh"
