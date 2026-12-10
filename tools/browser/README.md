# Browser renders

Renders the web rail (v1) and the top drawer (v2) with the placeholder engine, over a stand-in wallpaper.
Config comes from defaults and tasks go to a scratch folder, so no user file is read or written.

```bash
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom \
  $(find Sources -name '*.swift' ! -name main.swift) tools/browser/*.swift -o build/browser
mkdir -p build/browser-renders && build/browser Resources/Fonts build/browser-renders
```

Writes `browser-rail.png` and `browser-rail-library.png` (the rail out of the WEB row, with and without the
Library), and the drawer: `browser-drawer-handle.png`, `browser-drawer-open.png`, `browser-drawer-split.png`,
`browser-drawer-library.png` and `browser-drawer-notch.png` (the top bar split around an exposed notch).
