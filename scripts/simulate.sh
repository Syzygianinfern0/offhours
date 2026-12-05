#!/bin/bash
# Try Offhours with time sped up (1 min = 6 s), pretending you're home after hours.
# Uses its own data folder, so it never touches your real log. Quit from the menu bar icon.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
exec build/Offhours.app/Contents/MacOS/Offhours --simulate
