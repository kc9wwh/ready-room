#!/bin/bash
# Builds the VIEWSCREEN spike as a tiny .app, so WebKit keeps its sign-in under a stable bundle ID.
set -euo pipefail
cd "$(dirname "$0")/../.."
app=build/Viewscreen.app
mkdir -p "$app/Contents/MacOS"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" tools/viewscreen/main.swift -o "$app/Contents/MacOS/Viewscreen"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.readyroom.viewscreen-spike</string>
  <key>CFBundleName</key><string>Viewscreen</string>
  <key>CFBundleExecutable</key><string>Viewscreen</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app" >/dev/null
echo "built $app"
