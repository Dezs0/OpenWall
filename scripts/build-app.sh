#!/usr/bin/env bash
# Builds OpenWall.app (Apple Silicon) into ./dist and, with --dmg, a disk image.
# Usage: scripts/build-app.sh [--dmg] [version]
set -euo pipefail

cd "$(dirname "$0")/.."

MAKE_DMG=0
if [[ "${1:-}" == "--dmg" ]]; then MAKE_DMG=1; shift; fi
VERSION="${1:-0.1.0}"
VERSION="${VERSION#v}"
# Branch or PR builds get a dev version instead of the ref name.
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+ ]]; then VERSION="0.1.0-dev"; fi
BUILD="$(date +%Y%m%d%H%M)"

APP="dist/OpenWall.app"

echo "==> Building OpenWall ${VERSION} (arm64, release)"
swift build -c release --arch arm64

BIN="$(swift build -c release --arch arm64 --show-bin-path)/OpenWall"

rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OpenWall"
sed -e "s/__VERSION__/${VERSION}/" -e "s/__BUILD__/${BUILD}/" \
    Resources/Info.plist > "$APP/Contents/Info.plist"

echo "==> Ad-hoc signing"
codesign --force --deep --options runtime --entitlements Resources/OpenWall.entitlements --sign - "$APP"

echo "==> Built $APP"

if [[ $MAKE_DMG -eq 1 ]]; then
    DMG="dist/OpenWall-${VERSION}-arm64.dmg"
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "OpenWall" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
    rm -rf "$STAGE"
    echo "==> Built $DMG"
fi
