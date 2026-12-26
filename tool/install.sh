#!/bin/bash
# Builds Tap Runner, interface and control in one app, and installs it on the iPhone.
set -euo pipefail
cd "$(dirname "$0")/.."
source tool/device.sh

# Tap Runner is a switch in the owner's hand: while it is off, nothing may reach it, not even a new version.
allowed() {
  local apps
  apps=$(xcrun devicectl device info apps --device "$DEVICE" --bundle-id com.taprunner.app.xctrunner) ||
    { echo "Das iPhone ist nicht erreichbar." >&2; exit 1; }
  if grep -q com.taprunner.app.xctrunner <<<"$apps"; then tool/tap status >/dev/null || exit 1; fi
}
allowed
[ -f driver/token.txt ] || (umask 077; openssl rand -hex 32 > driver/token.txt)
flutter build ios-framework --no-debug --no-profile --output=build/frameworks
xcodebuild build-for-testing -quiet -project driver/TapRunner.xcodeproj -scheme TapRunner \
  -destination "id=$DEVICE" -derivedDataPath driver/build -allowProvisioningUpdates
allowed # the owner may have switched it off during the build
xcrun devicectl device install app --device "$DEVICE" driver/build/Build/Products/Debug-iphoneos/TapRunner-Runner.app
echo "Fertig. Tap Runner ist jetzt aus. Zum Einschalten auf dem iPhone auf das App-Symbol tippen."
