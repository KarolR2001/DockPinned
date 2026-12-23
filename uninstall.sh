#!/bin/bash
# Removes DockPinned together with its settings, login item and Accessibility permission.
set -uo pipefail
ID="io.github.karolr2001.DockPinned"

rm -f "$HOME/Library/LaunchAgents/$ID.agent.plist"
launchctl bootout "gui/$(id -u)/$ID.agent" >/dev/null 2>&1
pkill -x DockPinned
tccutil reset Accessibility "$ID" >/dev/null 2>&1
rm -rf "$HOME/Applications/DockPinned.app"
defaults delete "$ID" >/dev/null 2>&1
echo "DockPinned has been removed."
if security find-certificate -c "DockPinned Local" >/dev/null 2>&1; then
  echo "The certificate \"DockPinned Local\" is still in Keychain Access; delete it there if you no longer need it."
fi
