#!/bin/bash
# nSEA doctor: collect everything needed to debug a broken install.
#   curl -fsSL https://raw.githubusercontent.com/Pocimin/seb-unlock/main/doctor.sh | bash
# Writes ~/Desktop/nsea-doctor.txt - send that file back.
OUT="$HOME/Desktop/nsea-doctor.txt"
exec > >(tee "$OUT") 2>&1
echo "===== nSEA doctor $(date) ====="
echo "--- system"
sw_vers 2>/dev/null || true
uname -m
echo "--- apps"
for app in "/Applications/Safe Exam Browser (Patched).app" "/Applications/nSEA.app"; do
    if [ -d "$app" ]; then
        echo "FOUND: $app"
        /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist" 2>/dev/null | sed 's/^/  version: /'
        /usr/libexec/PlistBuddy -c "Print :LSEnvironment:DYLD_INSERT_LIBRARIES" "$app/Contents/Info.plist" 2>/dev/null | sed 's/^/  inject: /'
        codesign --verify --deep --strict "$app" 2>&1 | sed 's/^/  codesign: /' || true
        ls "$app/Contents/Frameworks" 2>/dev/null | grep -E "SEB(Unlock|FDA|TCC|KeyEmu)" | sed 's/^/  lib: /'
    else
        echo "MISSING: $app"
    fi
done
echo "--- support files"
ls -la "$HOME/Library/Application Support/SEBKeyEmu" 2>/dev/null || echo "no SEBKeyEmu support dir"
ls -la "$HOME/Library/Application Support/SEBPatched" 2>/dev/null | head -5 || echo "no SEBPatched dir"
echo "--- running processes"
pgrep -fl "Safe Exam Browser" 2>/dev/null || echo "SEB not running"
echo "--- opener log (/tmp/nsea-open.log)"
tail -40 /tmp/nsea-open.log 2>/dev/null || echo "(none)"
echo "--- key emulation log (/tmp/seb_keyemu.log)"
tail -40 /tmp/seb_keyemu.log 2>/dev/null || echo "(none)"
echo "--- patch log (/tmp/seb_status.log)"
tail -120 /tmp/seb_status.log 2>/dev/null || echo "(none)"
echo "--- interesting patch lines (whole log)"
grep -hE "autoload|reset|corrupt|HMAC|error|fail|staged|direct store|skipped|AI |hotkey" /tmp/seb_status.log 2>/dev/null | tail -30 || echo "(none)"
echo "--- latest SEB log"
L=$(ls -t "$HOME/Library/Logs/Safe Exam Browser"/*.log 2>/dev/null | head -1)
echo "file: $L"
[ -n "$L" ] && tail -80 "$L" | cut -c1-200
echo "--- interesting SEB log lines (whole file)"
[ -n "$L" ] && grep -E "reset|corrupt|HMAC|Open MainBrowserWindow with start URL|storeNewSEB|Configuration|config file|autoload" "$L" | tail -40 | cut -c1-200
echo "===== end ====="
