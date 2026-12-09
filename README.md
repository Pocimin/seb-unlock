# seb-unlock

Patched Safe Exam Browser 3.7.2 for macOS: no restrictions, key emulation
(present another config's keys) and an Agnes 3.0 Flash auto-answer overlay.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Pocimin/seb-unlock/main/install.sh | bash
```

The installer asks for a license key, downloads SEB 3.7.2 from the official
release, patches and ad-hoc signs it, installs `Safe Exam Browser (Patched).app`
and the `nSEA` opener, then asks once for your Agnes API key.

Requirements: macOS 12+, Xcode command line tools (`xcode-select --install`),
python3.

## Use

- Right-click the **original** exam `.seb` -> **Open With** -> **nSEA**.
  It computes the original keys, builds a permissive copy, stages it and
  launches SEB.
- `Shift+Z` inside SEB: ask Agnes about the visible page (answers `ABCD`,
  or the shortest final answer for math).
- `Shift+/`: toggle restrictions. The auto-answer overlay hides while
  restrictions are back on.

## Layout

```
install.sh            one-shot installer
uninstall.sh
payload/
  SEBUnlock.dylib     restriction / kiosk patches + AI overlay
  SEBFDA.dylib        Full Disk Access gate
  SEBTCC.dylib        TCC gate
  SEBKeyEmu.dylib     key emulation
  nSEA.app            "Open With" opener
  nsea.py sebkeys.py  config/key engine
  entitlements.plist
```

## License

The installer requires a license key signed by the author's key.
