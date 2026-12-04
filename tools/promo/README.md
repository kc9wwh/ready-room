# Promo images

Renders the real panel views with invented demo data (no calendar, network or Keychain access) to `docs/images/`.

```bash
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom \
  $(find Sources -name '*.swift' ! -name main.swift) tools/promo/main.swift -o build/promo
build/promo Resources/Fonts docs/images
```

Writes `panel.png` (720×2240) and `header.png` (2560×1280, 2:1 for a repo header or social preview). Edit the demo events in `demoModel()`.
