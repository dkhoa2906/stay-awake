#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SRC="$ROOT_DIR/app/Sources"
INFO_PLIST="$ROOT_DIR/app/Info.plist"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Stay Awake.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
RESOURCES_DIR="$APP_BUNDLE/Contents/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

swiftc \
  -O \
  -swift-version 6 \
  -framework Cocoa \
  -framework SwiftUI \
  -framework IOKit \
  -framework UserNotifications \
  "$APP_SRC/Models.swift" \
  "$APP_SRC/HealthMonitor.swift" \
  "$APP_SRC/PowerAssertionManager.swift" \
  "$APP_SRC/SocketServer.swift" \
  "$APP_SRC/StayAwakeController.swift" \
  "$APP_SRC/ContentView.swift" \
  "$APP_SRC/AppDelegate.swift" \
  "$APP_SRC/main.swift" \
  -o "$MACOS_DIR/StayAwake"

ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
ICON_ICNS="$BUILD_DIR/AppIcon.icns"
FALLBACK_ICNS="$ROOT_DIR/app/Resources/AppIcon.icns"
FALLBACK_PNG="$ROOT_DIR/app/Resources/AppIcon.png"

rm -rf "$ICONSET_DIR" "$ICON_ICNS"
if swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICONSET_DIR" >/dev/null 2>&1 && iconutil -c icns "$ICONSET_DIR" -o "$ICON_ICNS" >/dev/null 2>&1; then
  cp "$ICON_ICNS" "$RESOURCES_DIR/AppIcon.icns"
  cp "$ICONSET_DIR/icon_128x128@2x.png" "$RESOURCES_DIR/AppIcon.png"
else
  cp "$FALLBACK_ICNS" "$RESOURCES_DIR/AppIcon.icns"
  cp "$FALLBACK_PNG" "$RESOURCES_DIR/AppIcon.png"
fi

cp "$INFO_PLIST" "$APP_BUNDLE/Contents/Info.plist"
codesign --force --sign - "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
