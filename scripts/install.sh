#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/Stay Awake.app"
DEST_DIR="/Applications"

if [ ! -d "$APP_BUNDLE" ]; then
  "$ROOT_DIR/scripts/build-app.sh"
fi

echo "Installing Stay Awake.app to $DEST_DIR..."
rm -rf "$DEST_DIR/Stay Awake.app"
cp -R "$APP_BUNDLE" "$DEST_DIR/Stay Awake.app"
codesign --force --sign - "$DEST_DIR/Stay Awake.app"

if command -v claude >/dev/null 2>&1; then
  echo "Registering stay-awake MCP server in Claude Code (user scope)..."
  claude mcp remove -s user stay-awake >/dev/null 2>&1 || true
  claude mcp add -s user stay-awake -- node "$ROOT_DIR/mcp/src/index.mjs"
fi

echo "Done! Launch with: open -a 'Stay Awake'"
