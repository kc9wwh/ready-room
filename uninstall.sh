#!/bin/bash
# Removes Ready Room. Pass --purge to also delete ~/.config/ready-room, the app's saved preferences,
# and the local signing certificate.
LABEL="com.github.kc9wwh.ready-room"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
pkill -x ReadyRoom 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/Ready Room.app"
if [ "${1:-}" = "--purge" ]; then
  rm -rf "$HOME/.config/ready-room"
  defaults delete "$LABEL" 2>/dev/null
  security delete-identity -c "Ready Room Local Signing" 2>/dev/null \
    || security delete-certificate -c "Ready Room Local Signing" 2>/dev/null
fi
echo "Ready Room removed."
