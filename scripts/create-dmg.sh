#!/bin/sh
# Packages "build/VIXI.app" into a clean drag-to-Applications DMG ("dist/VIXI.dmg").
#
# Usage:
#   ./scripts/create-dmg.sh             Build VIXI.app (local ad-hoc) and create dist/VIXI.dmg
#   ./scripts/create-dmg.sh release     Build signed/notarized VIXI.app, create, sign, and notarize dist/VIXI.dmg
#
set -eu

MODE="${1:-local}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="VIXI"
APP_BUNDLE="$ROOT_DIR/build/${APP_NAME}.app"
DIST_DIR="$ROOT_DIR/dist"
DMG_PATH="$DIST_DIR/${APP_NAME}.dmg"
STAGE_DIR="$ROOT_DIR/build/dmg-stage"

if [ ! -f "$APP_BUNDLE/Contents/MacOS/$APP_NAME" ] || [ "$MODE" = "release" ]; then
    "$ROOT_DIR/scripts/build-app.sh" "$MODE"
fi

mkdir -p "$DIST_DIR"
rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"

cp -R "$APP_BUNDLE" "$STAGE_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "Creating ${DMG_PATH}..."
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGE_DIR"

if [ "$MODE" = "release" ]; then
    IDENTITY="${DEVELOPER_ID_APPLICATION:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)}"
    NOTARY_PROFILE="${NOTARY_PROFILE:-vixi-notary}"
    echo "Signing DMG with $IDENTITY..."
    codesign --force --timestamp --sign "$IDENTITY" "$DMG_PATH"
    echo "Notarizing DMG..."
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
    echo "Signed & notarized DMG ready: $DMG_PATH"
else
    echo "Created local DMG: $DMG_PATH"
    echo "Note: Local ad-hoc DMG is for testing only. Run './scripts/create-dmg.sh release' with Developer ID + notarytool credentials for public distribution."
fi
