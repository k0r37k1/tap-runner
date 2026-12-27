#!/bin/bash
# Builds Tap Runner, interface and control in one app, and installs it on the iPhone.
set -euo pipefail
cd "$(dirname "$0")/.."
source tool/device.sh

# Tap Runner is a switch in the owner's hand: while it is off, nothing may reach it, not even a new version.
APP_ID=com.taprunner.app.xctrunner
WAS_ON=
allowed() {
  local apps
  apps=$(xcrun devicectl device info apps --device "$DEVICE" --bundle-id "$APP_ID") ||
    { echo "Das iPhone ist nicht erreichbar." >&2; exit 1; }
  if grep -q "$APP_ID" <<<"$apps"; then tool/tap on >/dev/null || exit 1; WAS_ON=1; fi
}
allowed
if [ -n "$WAS_ON" ]; then echo "Tap Runner ist schon auf dem iPhone und wird ersetzt."; else echo "Tap Runner ist noch nicht auf dem iPhone."; fi
[ -f driver/token.txt ] || (umask 077; openssl rand -hex 32 > driver/token.txt)
flutter build ios-framework --no-debug --no-profile --output=build/frameworks
xcodebuild build-for-testing -quiet -project driver/TapRunner.xcodeproj -scheme TapRunner \
  -destination "id=$DEVICE" -derivedDataPath driver/build -allowProvisioningUpdates
allowed # the owner may have switched it off during the build
xcrun devicectl device install app --device "$DEVICE" driver/build/Build/Products/Debug-iphoneos/TapRunner-Runner.app
if [ -n "$WAS_ON" ]; then
  # iOS ends an app when it is replaced. The owner had it on, so it goes on again; only the owner switches it off.
  xcrun devicectl device process launch --device "$DEVICE" "$APP_ID"
  echo "Fertig. Tap Runner ist wieder ein."
else
  echo "Fertig. Zum Einschalten auf dem iPhone auf das App-Symbol tippen."
fi
