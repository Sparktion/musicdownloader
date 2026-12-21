#!/bin/bash
# Builds dist/Music Downloader.app from source, for Apple Silicon and Intel Macs (macOS 14+).
# Usage: scripts/build-app.sh [--install] [--zip] [--dmg]
#   --install  copies the app to ~/Applications
#   --zip      also makes dist/Music-Downloader-<version>.zip for a GitHub release
#   --dmg      also makes dist/Music-Downloader-<version>.dmg (drag the app to Applications)
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Music Downloader"
APP="dist/${APP_NAME}.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
ARCHS=(--arch arm64 --arch x86_64)

echo "Building ${APP_NAME} ${VERSION} (arm64 + x86_64)..."
swift build -c release "${ARCHS[@]}"
BIN_DIR="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

echo "Assembling ${APP}..."
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN_DIR}/MusicDownloader" "${APP}/Contents/MacOS/MusicDownloader"
cp Resources/Info.plist "${APP}/Contents/Info.plist"
cp Resources/AppIcon.icns "${APP}/Contents/Resources/AppIcon.icns"

# Ad-hoc signature: required to run on Apple Silicon. Not notarized (that needs a paid
# Apple Developer account), so macOS asks users to allow it once; see the README.
codesign --force --deep --sign - "${APP}" >/dev/null
echo "Built ${APP}"

for arg in "$@"; do
  case "$arg" in
    --install)
      mkdir -p "${HOME}/Applications"
      rm -rf "${HOME}/Applications/${APP_NAME}.app"
      cp -R "${APP}" "${HOME}/Applications/"
      echo "Installed to ~/Applications/${APP_NAME}.app"
      ;;
    --zip)
      ZIP="dist/Music-Downloader-${VERSION}.zip"
      rm -f "${ZIP}"
      ditto -c -k --keepParent "${APP}" "${ZIP}"
      echo "Zipped ${ZIP}"
      ;;
    --dmg)
      DMG="dist/Music-Downloader-${VERSION}.dmg"
      STAGE="dist/dmg"
      rm -rf "${STAGE}" "${DMG}"
      mkdir -p "${STAGE}"
      ditto "${APP}" "${STAGE}/${APP_NAME}.app"
      ln -s /Applications "${STAGE}/Applications"
      hdiutil create -quiet -volname "${APP_NAME}" -srcfolder "${STAGE}" -fs HFS+ -format UDZO "${DMG}"
      rm -rf "${STAGE}"
      echo "Made ${DMG}"
      ;;
  esac
done
