#!/bin/bash
# Builds DockPinned, installs it in ~/Applications and starts it. Run it again to update.
set -euo pipefail
cd "$(dirname "$0")"
ID="io.github.karolr2001.DockPinned"
CERTIFICATE="${SIGN_IDENTITY:-DockPinned Local}"
APP="$HOME/Applications/DockPinned.app"

if [[ "$(uname -s)" != "Darwin" || "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]]; then
  echo "DockPinned needs macOS 14 or later." >&2
  exit 1
fi
if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are missing. Run: xcode-select --install" >&2
  exit 1
fi

echo "Building…"
swift build -c release --product DockPinned
BINARY="$(swift build -c release --product DockPinned --show-bin-path)/DockPinned"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
NEW="$STAGE/DockPinned.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources"
cp Resources/Info.plist "$NEW/Contents/Info.plist"
cp -R Resources/AppIcon.icns Resources/*.lproj "$NEW/Contents/Resources/"
cp "$BINARY" "$NEW/Contents/MacOS/DockPinned"
strip -x "$NEW/Contents/MacOS/DockPinned"

AD_HOC=false
if security find-certificate -c "$CERTIFICATE" >/dev/null 2>&1; then
  codesign --force --sign "$CERTIFICATE" "$NEW"
else
  AD_HOC=true
  codesign --force --sign - "$NEW"
fi
codesign --verify --strict "$NEW"

# Replace the old version only once the new one is ready.
UPDATE=false
[[ -d "$APP" ]] && UPDATE=true
pkill -x DockPinned || true
for _ in {1..50}; do pgrep -x DockPinned >/dev/null || break; sleep 0.1; done
rm -rf "$APP"
mkdir -p "$(dirname "$APP")"
ditto "$NEW" "$APP"

if $AD_HOC && $UPDATE; then
  # The old permission belongs to the old build. Left in place it looks granted but does nothing.
  tccutil reset Accessibility "$ID" >/dev/null 2>&1 || true
  echo "Allow DockPinned in Accessibility again. To avoid this after updates, run scripts/create-certificate.sh once."
fi
open "$APP"
echo "Installed and started: $APP"
echo "If macOS asks, allow DockPinned in System Settings > Privacy & Security > Accessibility."
