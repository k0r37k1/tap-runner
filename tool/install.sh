#!/bin/bash
# Builds Tap Runner, interface and control in one app, and installs it on the iPhone.
set -euo pipefail
cd "$(dirname "$0")/.."
source tool/device.sh
[ -f driver/token.txt ] || (umask 077; openssl rand -hex 32 > driver/token.txt)
flutter build ios-framework --no-debug --no-profile --output=build/frameworks
xcodebuild build-for-testing -quiet -project driver/TapRunner.xcodeproj -scheme TapRunner \
  -destination "id=$DEVICE" -derivedDataPath driver/build -allowProvisioningUpdates
xcrun devicectl device install app --device "$DEVICE" driver/build/Build/Products/Debug-iphoneos/TapRunner-Runner.app
echo "Fertig. Der erste tool/tap-Befehl startet Tap Runner, zum Beispiel: tool/tap look"
