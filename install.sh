#!/bin/bash
# seb-unlock installer.
#
#   curl -fsSL https://raw.githubusercontent.com/Pocimin/seb-unlock/main/install.sh | bash
#
# Downloads Safe Exam Browser 3.7.2, patches it (no restrictions, key
# emulation, AI auto-answer), signs it ad-hoc and installs it together with
# the nSEA opener. Requires macOS 12+ and Xcode command line tools
# (codesign, perl, openssl and the other built-in tools).
set -euo pipefail

REPO="Pocimin/seb-unlock"
BRANCH="main"
SEB_VER="3.7.2"
SEB_DMG_URL="https://github.com/SafeExamBrowser/seb-mac/releases/download/${SEB_VER}/SafeExamBrowser-${SEB_VER}.dmg"
SEB_DMG_SHA="a3e1936174a3e75bbe013f5aaf8a9af9d66c3a6d6ddaced608d0223837f0a8ab"
APP_NAME="Safe Exam Browser (Patched).app"
DEST="${SEB_UNLOCK_DEST:-/Applications/$APP_NAME}"
OPENER_DEST="/Applications/nSEA.app"
SUPPORT="$HOME/Library/Application Support/SEBKeyEmu"

PUBKEY="$(cat <<'EOF'
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEArYvvjC3+X14KpQ7/XLR8
fmfFfPmyHNBZM+jM/0EEwEiiK9/t1Fj0H7dqjuSUFHT4qLIWNQ6ROtDmUr7/nfSj
mN0khqNJkeGtzSCCt1EDTqXFhBdEp/sHc5YGVx3fEC694iaL/UvPk2QE8A/Cz+3V
275PNJwsjmUg/P3qYPyJr+fYlBpT5gFto2RywSn5is2bCetIB2pukyWUZsJOPOuS
vOCPQErtuqZHR531HEyJmmt5pStWApTERXzy56y5LZGqDl2/G0LFpBddC2zKMeVE
8Pvg3EW624QCQatCOlvCoPm/9nEWOual4+FpggNdgpZUcJnF99nLLb5laNV4gNYP
3wIDAQAB
-----END PUBLIC KEY-----
EOF
)"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

ask() { # ask <prompt> <var> [secret]
    local prompt="$1" var="$2" secret="${3:-}" value=""
    if [ -r /dev/tty ]; then
        printf '%s' "$prompt" >/dev/tty
        if [ "$secret" = secret ]; then IFS= read -rs value </dev/tty; printf '\n' >/dev/tty
        else IFS= read -r value </dev/tty; fi
    fi
    printf -v "$var" '%s' "$value"
}

b64url() {
    local s="$1" pad=""
    case $(( ${#s} % 4 )) in
        2) pad="==" ;;
        3) pad="=" ;;
    esac
    printf '%s%s' "$s" "$pad" | tr '_-' '/+' | openssl base64 -d -A
}

verify_license() {
    local lic="$1" td payload sig
    case "$lic" in NSEA1.*) ;; *) return 1 ;; esac
    payload="${lic#NSEA1.}"; payload="${payload%%.*}"
    sig="${lic##*.}"
    td="$(mktemp -d)"
    b64url "$payload" > "$td/payload"
    b64url "$sig" > "$td/sig"
    printf '%s\n' "$PUBKEY" > "$td/pub.pem"
    if ! openssl dgst -sha256 -verify "$td/pub.pem" -signature "$td/sig" "$td/payload" >/dev/null 2>&1; then
        rm -rf "$td"; return 1
    fi
    local lic_id exp exp_epoch
    lic_id="$(sed -nE 's/.*"id":"([^"]*)".*/\1/p' "$td/payload" | head -1)"
    exp="$(sed -nE 's/.*"exp":"([0-9]{4}-[0-9]{2}-[0-9]{2})".*/\1/p' "$td/payload" | head -1)"
    if [ -n "$exp" ]; then
        exp_epoch="$(date -j -f "%Y-%m-%d %H:%M:%S" "$exp 23:59:59" +%s 2>/dev/null || date -d "$exp 23:59:59" +%s 2>/dev/null || echo 0)"
        if [ "${exp_epoch:-0}" -gt 0 ] && [ "$(date +%s)" -gt "$exp_epoch" ]; then
            warn "license expired on $exp"
            rm -rf "$td"; return 1
        fi
    fi
    say "license ok: ${lic_id:-?} (expires ${exp:-never})"
    rm -rf "$td"
    return 0
}

# ------------------------------------------------------------------ checks
[ "$(uname -s)" = Darwin ] || die "macOS only."
command -v openssl >/dev/null 2>&1 || die "openssl missing."
command -v codesign >/dev/null 2>&1 || die "codesign missing (Xcode command line tools)."

# ------------------------------------------------------------------ license
if [ "${SEB_UNLOCK_SKIP_LICENSE:-0}" != 1 ]; then
    LICENSE="${NSEA_LICENSE:-}"
    if [ -z "$LICENSE" ]; then
        say "This installer is licensed. Paste your license key."
        ask "License: " LICENSE
    fi
    [ -n "$LICENSE" ] || die "no license key."
    verify_license "$LICENSE" || die "invalid or expired license key."
fi

# ------------------------------------------------------------------ payload
SELF_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -n "$SELF_DIR" ] && [ -d "$SELF_DIR/payload" ]; then
    ROOT="$SELF_DIR"
else
    say "fetching seb-unlock from GitHub"
    TMPROOT="$(mktemp -d)"
    curl -fsSL "https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz" -o "$TMPROOT/src.tgz" \
        || die "cannot download $REPO (is the repo public?)"
    tar xzf "$TMPROOT/src.tgz" -C "$TMPROOT"
    ROOT="$(find "$TMPROOT" -maxdepth 2 -type d -name 'seb-unlock-*' | head -1)"
    [ -n "$ROOT" ] || die "bad archive."
fi
PAYLOAD="$ROOT/payload"
[ -d "$PAYLOAD" ] || die "payload missing."

# ------------------------------------------------------------------ SEB download
CACHE="$HOME/Library/Caches/seb-unlock"
mkdir -p "$CACHE"
DMG="$CACHE/SafeExamBrowser-$SEB_VER.dmg"
if [ ! -f "$DMG" ] || [ "$(shasum -a 256 "$DMG" | awk '{print $1}')" != "$SEB_DMG_SHA" ]; then
    say "downloading Safe Exam Browser $SEB_VER"
    curl -fL "$SEB_DMG_URL" -o "$DMG.part"
    mv "$DMG.part" "$DMG"
fi
[ "$(shasum -a 256 "$DMG" | awk '{print $1}')" = "$SEB_DMG_SHA" ] || die "SEB download checksum mismatch."

MNT=$(hdiutil attach -nobrowse -readonly "$DMG" | awk -F'\t' '/\/Volumes\//{print $NF; exit}')
[ -n "$MNT" ] || die "could not mount the SEB disk image."
SRC_APP="$(find "$MNT" -maxdepth 2 -name 'Safe Exam Browser.app' 2>/dev/null | head -1 || true)"
[ -n "$SRC_APP" ] || { hdiutil detach "$MNT" >/dev/null; die "SEB.app not found in the disk image."; }

mkdir -p "$SUPPORT/original"
if [ ! -d "$SUPPORT/original/Safe Exam Browser.app" ]; then
    cp -R "$SRC_APP" "$SUPPORT/original/Safe Exam Browser.app"
fi

say "installing to $DEST"
pkill -9 -f "Contents/MacOS/Safe Exam Browser" 2>/dev/null || true
sleep 1
rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
cp -R "$SRC_APP" "$DEST"
hdiutil detach "$MNT" >/dev/null
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

BIN="$DEST/Contents/MacOS/Safe Exam Browser"
[ -f "$BIN" ] || die "binary not found."

# ------------------------------------------------------------------ patch
say "patching (__RESTRICT -> __XESTRICT)"
perl -0777 -pi -e 's/__RESTRICT/__XESTRICT/g' "$BIN"

say "injecting libraries"
mkdir -p "$DEST/Contents/Frameworks"
INJECT=""
for lib in SEBUnlock SEBFDA SEBTCC SEBKeyEmu; do
    cp "$PAYLOAD/$lib.dylib" "$DEST/Contents/Frameworks/$lib.dylib"
    INJECT="$INJECT${INJECT:+:}@executable_path/../Frameworks/$lib.dylib"
done
PLIST="$DEST/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :LSEnvironment dict" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Set :LSEnvironment:DYLD_INSERT_LIBRARIES $INJECT" "$PLIST" >/dev/null 2>&1 \
    || /usr/libexec/PlistBuddy -c "Add :LSEnvironment:DYLD_INSERT_LIBRARIES string $INJECT" "$PLIST"

say "signing (ad-hoc)"
ENT="$PAYLOAD/entitlements.plist"
for lib in SEBUnlock SEBFDA SEBTCC SEBKeyEmu; do
    codesign --force --sign - --timestamp=none --options runtime --entitlements "$ENT" \
        "$DEST/Contents/Frameworks/$lib.dylib" >/dev/null 2>&1
done
codesign --force --sign - --timestamp=none --options runtime --entitlements "$ENT" "$BIN" >/dev/null 2>&1
codesign --force --sign - --timestamp=none --options runtime --entitlements "$ENT" "$DEST" >/dev/null 2>&1
codesign --verify --deep --strict "$DEST" >/dev/null 2>&1 || die "signature verification failed."

# ------------------------------------------------------------------ support files
mkdir -p "$SUPPORT"
if [ "${SEB_UNLOCK_SKIP_LICENSE:-0}" != 1 ] && [ -n "${LICENSE:-}" ]; then
    printf '{"license":"%s","exp":"%s","id":"%s"}\n' \
        "$LICENSE" \
        "$(b64url "${LICENSE#NSEA1.}" | sed -nE 's/.*"exp":"([0-9]{4}-[0-9]{2}-[0-9]{2})".*/\1/p' | head -1)" \
        "$(b64url "${LICENSE#NSEA1.}" | sed -nE 's/.*"id":"([^"]*)".*/\1/p' | head -1)" \
        > "$SUPPORT/license.json"
    if [ -f "$PAYLOAD/license-guard.sh" ]; then
        cp "$PAYLOAD/license-guard.sh" "$SUPPORT/license-guard.sh"
        chmod +x "$SUPPORT/license-guard.sh"
        mkdir -p "$HOME/Library/LaunchAgents"
        cat > "$HOME/Library/LaunchAgents/com.nsea.licenseguard.plist" <<AGENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.nsea.licenseguard</string>
  <key>ProgramArguments</key><array>
    <string>/bin/bash</string>
    <string>$SUPPORT/license-guard.sh</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>12</integer></dict>
</dict></plist>
AGENT
        launchctl unload "$HOME/Library/LaunchAgents/com.nsea.licenseguard.plist" 2>/dev/null || true
        launchctl load "$HOME/Library/LaunchAgents/com.nsea.licenseguard.plist" 2>/dev/null || true
    fi
fi
AGNES_FILE="$SUPPORT/agnes.key"
if [ ! -s "$AGNES_FILE" ] && [ "${SEB_UNLOCK_SKIP_LICENSE:-0}" != 1 ]; then
    say "Agnes API key for the Shift+Z auto-answer (leave empty to skip)."
    AGNES=""
    ask "Agnes key: " AGNES
    [ -n "$AGNES" ] && printf '%s\n' "$AGNES" > "$AGNES_FILE" && chmod 600 "$AGNES_FILE"
fi

# ------------------------------------------------------------------ opener
if [ -d "$PAYLOAD/nSEA.app" ]; then
    say "installing the nSEA opener"
    rm -rf "$OPENER_DEST"
    cp -R "$PAYLOAD/nSEA.app" "$OPENER_DEST"
    LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    [ -x "$LSREG" ] && "$LSREG" -f "$OPENER_DEST" || true
fi

say "done."
cat <<EOF

  Safe Exam Browser (Patched):  $DEST
  nSEA opener:                  $OPENER_DEST
  Keys / API key:               $SUPPORT

  Take an exam:
    right-click the original exam .seb  ->  Open With  ->  nSEA

  Hotkeys inside SEB:
    Shift+Z   ask Agnes about the visible question
    Shift+/   toggle restrictions (auto-answer hides while locked)
EOF
