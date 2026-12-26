#!/bin/bash
# Xcode names the test runner app itself. After each build (scheme post-action) it gets Tap Runner's name, icon and
# visible flow folder, and is signed again with the same identity and entitlements.
set -euo pipefail
APP="$BUILT_PRODUCTS_DIR/TapRunner-Runner.app"
PLIST="$APP/Info.plist"
ICON="$SRCROOT/../ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
IDENTITY=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)
sips -z 120 120 "$ICON" --out "$APP/AppIcon60x60@2x.png"
sips -z 180 180 "$ICON" --out "$APP/AppIcon60x60@3x.png"
plutil -replace CFBundleDisplayName -string "Tap Runner" "$PLIST"
plutil -replace CFBundleIcons -json '{"CFBundlePrimaryIcon":{"CFBundleIconFiles":["AppIcon60x60"]}}' "$PLIST"
plutil -replace NSPhotoLibraryAddUsageDescription -string "Damit Flows Bilder und Videos in deine Fotos legen können." "$PLIST"
plutil -remove NSPhotoLibraryUsageDescription "$PLIST" 2>/dev/null || true
plutil -replace UIFileSharingEnabled -bool true "$PLIST"
plutil -replace LSSupportsOpeningDocumentsInPlace -bool true "$PLIST"
codesign -f -s "$IDENTITY" --preserve-metadata=entitlements,identifier "$APP"
