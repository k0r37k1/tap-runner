#!/bin/bash
# Starts Tap Runner on the iPhone through Xcode's test service. Keep this running; Ctrl+C stops it.
set -euo pipefail
cd "$(dirname "$0")/.."
source tool/device.sh
echo "Tap Runner startet. iPhone entsperrt lassen, dieses Fenster offen lassen, Strg+C beendet."
exec caffeinate -i xcodebuild test-without-building -project driver/TapRunner.xcodeproj -scheme TapRunner \
  -destination "id=$DEVICE" -derivedDataPath driver/build -collect-test-diagnostics never -only-testing:TapRunner/TapRunner/testServe
