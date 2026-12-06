#!/bin/bash
# Ready Room installer. Builds the app from this checkout with the Xcode command-line tools,
# installs it to ~/Applications and starts it at login. Re-run it to update; your config is kept.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Ready Room"
BUNDLE_ID="com.github.kc9wwh.ready-room"
EXEC="ReadyRoom"
BUILD="$HERE/build"
STAGED="$BUILD/$APP_NAME.app"
DEST="$HOME/Applications/$APP_NAME.app"
LABEL="$BUNDLE_ID"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
CONFIG_DIR="$HOME/.config/ready-room"
UID_NUM="$(id -u)"

# This app's earlier name, LCARS Ops.
PREV_LABEL="com.github.kc9wwh.lcars-ops"
PREV_APP="$HOME/Applications/LCARS Ops.app"
PREV_CONFIG="$HOME/.config/lcars-ops"
PREV_SIGN="LCARS Ops Local Signing"

SIGN_NAME="Ready Room Local Signing"
LOGIN_KC="$HOME/Library/Keychains/login.keychain-db"

say() { printf '\033[1;33m▌\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m▌ %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "Ready Room runs on macOS only."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 14 ] || die "Ready Room needs macOS 14 (Sonoma) or later."
command -v swiftc >/dev/null 2>&1 || die "The Swift compiler isn't installed. Run: xcode-select --install"

# A self-signed code-signing certificate in your login keychain gives the app a stable identity, so macOS
# keeps its calendar and Spotify approvals across reinstalls. It never leaves this Mac; no Apple account involved.
have_identity() { security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$SIGN_NAME\""; }

ensure_signing_identity() {
  have_identity && return 0
  tmp="$(mktemp -d)"
  if security find-certificate -c "$SIGN_NAME" -p "$LOGIN_KC" > "$tmp/cert.pem" 2>/dev/null; then
    say "Re-trusting the existing \"$SIGN_NAME\" certificate (macOS will ask for your password)"
  else
    [ -t 0 ] || { rm -rf "$tmp"; return 1; }
    read -r -p "▌ Create a local signing certificate so macOS remembers calendar and Spotify approvals across reinstalls? [Y/n] " ans || true
    case "${ans:-y}" in [Yy]*) ;; *) rm -rf "$tmp"; return 1 ;; esac
    printf '%s\n' "[req]" "distinguished_name = dn" "x509_extensions = ext" "prompt = no" \
      "[dn]" "CN = $SIGN_NAME" \
      "[ext]" "basicConstraints = critical,CA:false" "keyUsage = critical,digitalSignature" \
      "extendedKeyUsage = critical,codeSigning" > "$tmp/cfg"
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cfg" \
      -keyout "$tmp/key.pem" -out "$tmp/cert.pem" >/dev/null 2>&1
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$SIGN_NAME" \
      -passout pass:ready-room -out "$tmp/id.p12" >/dev/null 2>&1
    security import "$tmp/id.p12" -k "$LOGIN_KC" -P ready-room -T /usr/bin/codesign >/dev/null
    say "Trusting the certificate for code signing (macOS will ask for your password)"
  fi
  security add-trusted-cert -r trustRoot -p codeSign -k "$LOGIN_KC" "$tmp/cert.pem"
  rm -rf "$tmp"
  have_identity
}

if ! have_identity && security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$PREV_SIGN\""; then
  SIGN_NAME="$PREV_SIGN"
fi
if ensure_signing_identity; then SIGN_AS="$SIGN_NAME"; else SIGN_AS="-"; fi

say "Building $APP_NAME"
rm -rf "$BUILD"
mkdir -p "$STAGED/Contents/MacOS" "$STAGED/Contents/Resources/Fonts" "$STAGED/Contents/Resources/Voices"
swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -module-name "$EXEC" \
  "$HERE"/Sources/*.swift \
  -o "$STAGED/Contents/MacOS/$EXEC"
cp "$HERE/Resources/Info.plist" "$STAGED/Contents/Info.plist"
cp "$HERE/Resources/config.example.json" "$STAGED/Contents/Resources/"
cp "$HERE"/Resources/Fonts/* "$STAGED/Contents/Resources/Fonts/"
cp -R "$HERE/Resources/Voices/." "$STAGED/Contents/Resources/Voices/"
# Signed with the local certificate when there is one, otherwise ad hoc (Apple silicon requires a signature).
# The first time, macOS may ask whether codesign may use the certificate's key: choose Always Allow.
if [ "$SIGN_AS" != "-" ] && codesign --force --sign "$SIGN_AS" --identifier "$BUNDLE_ID" "$STAGED" >/dev/null 2>&1; then
  say "Signed with \"$SIGN_NAME\""
else
  codesign --force --sign - --identifier "$BUNDLE_ID" "$STAGED" >/dev/null 2>&1
  say "Signed ad hoc: macOS will ask for calendar and Spotify access again after each reinstall"
fi

say "Installing to $DEST"
launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
pkill -x "$EXEC" 2>/dev/null || true
if [ -d "$PREV_APP" ] || [ -f "$HOME/Library/LaunchAgents/$PREV_LABEL.plist" ]; then
  launchctl bootout "gui/$UID_NUM/$PREV_LABEL" 2>/dev/null || true
  pkill -x LCARSOps 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$PREV_LABEL.plist"
  rm -rf "$PREV_APP"
  say "Replaced LCARS Ops with $APP_NAME"
fi
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$STAGED" "$DEST"

if [ ! -f "$CONFIG_DIR/config.json" ]; then
  mkdir -p "$CONFIG_DIR"
  if [ -f "$PREV_CONFIG/config.json" ]; then
    cp "$PREV_CONFIG/config.json" "$CONFIG_DIR/config.json" && rm -rf "$PREV_CONFIG"
    say "Moved your config to $CONFIG_DIR"
  else
    cp "$HERE/Resources/config.example.json" "$CONFIG_DIR/config.json"
  fi
fi

if defaults read "$PREV_LABEL" >/dev/null 2>&1 && ! defaults read "$BUNDLE_ID" >/dev/null 2>&1; then
  defaults export "$PREV_LABEL" - | defaults import "$BUNDLE_ID" - && defaults delete "$PREV_LABEL" >/dev/null 2>&1
  say "Carried over your calendar choices"
fi

say "Starting at login (LaunchAgent $LABEL)"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$DEST/Contents/MacOS/$EXEC</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
EOF
launchctl bootstrap "gui/$UID_NUM" "$PLIST"

say "Done. Settings live in $CONFIG_DIR/config.json (or use the menu bar item)."
say "macOS will ask for calendar access, and, if Spotify is open, whether Ready Room may control it."
