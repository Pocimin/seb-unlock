#!/bin/bash
# Runs from a LaunchAgent: once the stored license is expired, put the stock
# Safe Exam Browser back and disable the nSEA opener.
set -u
SUPPORT="$HOME/Library/Application Support/SEBKeyEmu"
LICENSE_FILE="$SUPPORT/license.json"
PATCHED="/Applications/Safe Exam Browser (Patched).app"
OPENER="/Applications/nSEA.app"
ORIGINAL="$SUPPORT/original/Safe Exam Browser.app"
EXPIRED="$SUPPORT/expired"
AGENT="$HOME/Library/LaunchAgents/com.nsea.licenseguard.plist"

[ -f "$LICENSE_FILE" ] || exit 0
exp="$(sed -nE 's/.*"exp":"([0-9]{4}-[0-9]{2}-[0-9]{2})".*/\1/p' "$LICENSE_FILE" | head -1)"
[ -n "$exp" ] || exit 0
exp_epoch="$(date -j -f "%Y-%m-%d %H:%M:%S" "$exp 23:59:59" +%s 2>/dev/null || date -d "$exp 23:59:59" +%s 2>/dev/null || echo 0)"
[ "${exp_epoch:-0}" -gt 0 ] || exit 0
[ "$(date +%s)" -le "$exp_epoch" ] && exit 0

mkdir -p "$EXPIRED"
pkill -9 -f "Contents/MacOS/Safe Exam Browser" 2>/dev/null || true
if [ -d "$PATCHED" ]; then
    rm -rf "$EXPIRED/Safe Exam Browser (Patched).app"
    mv "$PATCHED" "$EXPIRED/Safe Exam Browser (Patched).app" 2>/dev/null || true
fi
if [ -d "$ORIGINAL" ] && [ ! -d "/Applications/Safe Exam Browser.app" ]; then
    cp -R "$ORIGINAL" "/Applications/Safe Exam Browser.app" 2>/dev/null || true
fi
if [ -d "$OPENER" ]; then
    rm -rf "$EXPIRED/nSEA.app"
    mv "$OPENER" "$EXPIRED/nSEA.app" 2>/dev/null || true
fi
launchctl unload "$AGENT" 2>/dev/null || true
exit 0
