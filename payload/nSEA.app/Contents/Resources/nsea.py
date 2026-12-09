#!/usr/bin/env python3
"""nSEA - (not) Safe Exam Addon.

Compute the keys a Safe Exam Browser exam server expects, from any .seb
config file, and optionally prepare a permissive config plus an emulator
key file for the SEBKeyEmu dylib.

Examples:
    nsea.py config.seb
    nsea.py config.seb "https://exam.example/mod/quiz/view.php?id=565"
    nsea.py config.seb --json
    nsea.py config.seb --keys-out ~/Library/Application\\ Support/SEBKeyEmu/keys.json
    nsea.py config.seb --make-config my-open.seb --start-url https://exam/...

Formats: XML/binary plist, gzip, plnd, pswd, pwcc (password asked or --password).
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import sys

from sebkeys import (SebConfigError, browser_exam_key, config_key, header_hash,
                     load_seb)

# Settings flipped when building a permissive config. Unknown keys are
# ignored by SEB, so this is safe across versions.
PERMISSIVE = {
    "allowSwitchToApplications": True,
    "allowFlashFullscreen": True,
    "allowQuit": True,
    "allowPreferencesWindow": True,
    "allowBrowsingBackForward": True,
    "allowScreenCapture": True,
    "allowScreenSharing": True,
    "allowWindowCapture": True,
    "allowUserSwitching": True,
    "allowAudioCapture": True,
    "allowVideoCapture": True,
    "browserWindowAllowAddressBar": True,
    "browserWindowAllowReload": True,
    "browserWindowAllowBackForward": True,
    "browserWindowAllowFlashFullscreen": True,
    "showMenuBar": False,
    "showTaskBar": True,
    "showReloadButton": True,
    "showQuitButton": True,
    "clipboardPolicy": 0,
    "detectAccessibilityApps": False,
    "enablePrivateClipboard": False,
    "enablePrivateClipboardMacEnforce": False,
    "enableAppSwitcherCheck": False,
    "enableScreenProctoring": False,
    "enableURLFilter": False,
    "URLFilterRules": [],
    "enablePrintScreen": True,
    "enableZoomPage": True,
    "enableZoomText": True,
    "sendBrowserExamKey": True,
}

# Never carry secrets or stale key material into a derived config.
STRIPPED = ("hashedQuitPassword", "hashedAdminPassword", "quitPassword",
            "adminPassword", "configKey", "configKeySalt", "configKeyContainedKeys",
            "examKeySalt")


def build_permissive(cfg: dict, start_url: str | None) -> dict:
    out = dict(cfg)
    for key in STRIPPED:
        out.pop(key, None)
    out.update(PERMISSIVE)
    out["browserExamKey"] = ""
    if start_url:
        out["startURL"] = start_url
    return out


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        description="Compute Safe Exam Browser keys/headers from a .seb config.")
    ap.add_argument("config", help=".seb config file")
    ap.add_argument("urls", nargs="*", help="URLs to hash (default: startURL)")
    ap.add_argument("--password", help="password for encrypted configs")
    ap.add_argument("--json", action="store_true", help="machine-readable output")
    ap.add_argument("--keys-out", metavar="FILE",
                    help="write keys.json for the SEBKeyEmu dylib")
    ap.add_argument("--make-config", metavar="OUT.seb",
                    help="write a permissive copy of the config")
    ap.add_argument("--start-url", help="override startURL in the derived config")
    ap.add_argument("--no-permissive", action="store_true",
                    help="with --make-config, only rewrite, don't lift restrictions")
    args = ap.parse_args(argv)

    try:
        cfg = load_seb(args.config, args.password)
    except (SebConfigError, OSError) as exc:
        print(f"nsea: {exc}", file=sys.stderr)
        return 1

    ckey = config_key(cfg)
    bek = browser_exam_key(cfg)
    start = args.start_url or cfg.get("startURL") or ""
    urls = args.urls or ([start] if start else [])

    if args.keys_out:
        os.makedirs(os.path.dirname(os.path.abspath(args.keys_out)), exist_ok=True)
        data = {}
        if os.path.exists(args.keys_out):
            try:
                with open(args.keys_out, encoding="utf-8") as fh:
                    data = json.load(fh)
            except (OSError, ValueError):
                data = {}
        if start:
            configs = data.get("configs")
            if not isinstance(configs, dict):
                configs = {}
            configs[start] = {"configKey": ckey, "browserExamKey": bek or ""}
            data = {"configs": configs}
        else:
            data = {"configKey": ckey, "browserExamKey": bek or ""}
        with open(args.keys_out, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2)
            fh.write("\n")
        print(f"wrote {args.keys_out}", file=sys.stderr)

    if args.make_config:
        out_cfg = cfg if args.no_permissive else build_permissive(cfg, start)
        with open(args.make_config, "wb") as fh:
            plistlib.dump(out_cfg, fh, fmt=plistlib.FMT_XML, sort_keys=False)
        print(f"wrote {args.make_config}", file=sys.stderr)

    if args.json:
        json.dump({
            "configKey": ckey,
            "browserExamKey": bek,
            "startURL": start,
            "headers": {u: {
                "X-SafeExamBrowser-ConfigKeyHash": header_hash(u, ckey),
                **({"X-SafeExamBrowser-RequestHash": header_hash(u, bek)}
                   if bek else {}),
            } for u in urls},
        }, sys.stdout, indent=2)
        print()
        return 0

    print(f"# config key : {ckey}")
    if bek:
        print(f"# exam key   : {bek}")
    for u in urls:
        print(f"# url        : {u}")
        print(f"X-SafeExamBrowser-ConfigKeyHash: {header_hash(u, ckey)}")
        if bek:
            print(f"X-SafeExamBrowser-RequestHash: {header_hash(u, bek)}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        sys.exit(130)
