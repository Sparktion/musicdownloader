#!/bin/bash
# Builds dist/Music Downloader.app from source.
# Usage: scripts/build-app.sh [--install]   (--install copies it to ~/Applications)
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Music Downloader"
APP="dist/$APP_NAME.app"

echo "Building release…"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "Assembling $APP…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MusicDownloader" "$APP/Contents/MacOS/MusicDownloader"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature so macOS will run it locally.
codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$APP_NAME.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed to ~/Applications/$APP_NAME.app"
fi
