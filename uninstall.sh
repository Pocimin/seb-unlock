#!/bin/bash
# Remove seb-unlock: the patched app, the nSEA opener and (optionally) the keys.
set -euo pipefail
APP="/Applications/Safe Exam Browser (Patched).app"
OPENER="/Applications/nSEA.app"
SUPPORT="$HOME/Library/Application Support/SEBKeyEmu"
CACHE="$HOME/Library/Caches/seb-unlock"

pkill -9 -f "Contents/MacOS/Safe Exam Browser" 2>/dev/null || true
rm -rf "$APP" "$OPENER"
read -r -p "Remove keys and the Agnes key in $SUPPORT? [y/N] " ans || ans=""
case "$ans" in [yY]*) rm -rf "$SUPPORT" ;; esac
read -r -p "Remove the downloaded SEB installer cache? [y/N] " ans2 || ans2=""
case "$ans2" in [yY]*) rm -rf "$CACHE" ;; esac
echo "removed."
