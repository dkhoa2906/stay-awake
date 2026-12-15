#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/app/Info.plist")"
DIST_DIR="$ROOT_DIR/dist"
ZIP="$DIST_DIR/StayAwake-v$VERSION.zip"

"$ROOT_DIR/scripts/build-app.sh"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/build/Stay Awake.app" "$ZIP"
cp "$ROOT_DIR/mcp/src/index.mjs" "$DIST_DIR/stay-awake-mcp.mjs"

echo "Packaged: $ZIP"
echo "Packaged: $DIST_DIR/stay-awake-mcp.mjs"
