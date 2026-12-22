#!/bin/sh
# Builds "VIXI.app" as a native macOS application bundle.
#
# Usage:
#   ./scripts/build-app.sh              Build universal (or native) VIXI.app with ad-hoc signing (local dev only)
#   ./scripts/build-app.sh release      Build universal VIXI.app, Developer ID sign with hardened runtime, and notarize
#
set -eu

MODE="${1:-local}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="VIXI"
APP_BUNDLE="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ENTITLEMENTS="$ROOT_DIR/Entitlements/HAPTIC.entitlements"
ICON_PATH="$ROOT_DIR/Resources/AppIcon.icns"
LOGO_DIR="$ROOT_DIR/Sources/HapticApp/Resources"

fail() {
    printf '\n  VIXI build error: %s\n\n' "$1" >&2
    exit 1
}

[ "$(uname -s)" = "Darwin" ] || fail "VIXI can only be built on macOS."
command -v swift >/dev/null 2>&1 || fail "Swift toolchain not found. Install Xcode or Command Line Tools (xcode-select --install)."

if [ ! -f "$ICON_PATH" ]; then
    echo "Generating VIXI AppIcon.icns..."
    swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICON_PATH" "$LOGO_DIR/VixiLogo.png"
fi

mkdir -p "$ROOT_DIR/build"

echo "Building VIXI (arm64)..."
swift build -c release --arch arm64 --product "$APP_NAME"
ARM64_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
ARM64_BIN="$ROOT_DIR/build/VIXI-arm64"
cp "$ARM64_DIR/$APP_NAME" "$ARM64_BIN"

echo "Building VIXI (x86_64)..."
X86_BIN=""
if swift build -c release --arch x86_64 --product "$APP_NAME"; then
    X86_DIR="$(swift build -c release --arch x86_64 --show-bin-path)"
    X86_BIN="$ROOT_DIR/build/VIXI-x86_64"
    cp "$X86_DIR/$APP_NAME" "$X86_BIN"
else
    if [ "$MODE" = "release" ]; then
        fail "Universal release build requires both arm64 and x86_64 compilation to succeed."
    fi
    echo "  Note: x86_64 cross-compilation unavailable on this toolchain; building single-arch arm64."
fi

echo "Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

if [ -n "$X86_BIN" ] && [ -f "$X86_BIN" ]; then
    lipo -create "$ARM64_BIN" "$X86_BIN" -output "$MACOS_DIR/$APP_NAME"
    rm -f "$ARM64_BIN" "$X86_BIN"
else
    mv "$ARM64_BIN" "$MACOS_DIR/$APP_NAME"
fi
chmod +x "$MACOS_DIR/$APP_NAME"

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ICON_PATH" "$RESOURCES_DIR/AppIcon.icns"
cp "$LOGO_DIR/VixiLogo.png" "$RESOURCES_DIR/VixiLogo.png"
cp "$LOGO_DIR/VixiLogoTemplate.png" "$RESOURCES_DIR/VixiLogoTemplate.png"

# Copy SwiftPM resource bundle if generated alongside the binary
if [ -d "$ARM64_DIR/VIXI_HapticApp.bundle" ]; then
    cp -R "$ARM64_DIR/VIXI_HapticApp.bundle" "$RESOURCES_DIR/"
fi

printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

if [ "$MODE" = "release" ]; then
    IDENTITY="${DEVELOPER_ID_APPLICATION:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)}"
    [ -n "$IDENTITY" ] || fail "No Developer ID Application certificate found in Keychain. Set DEVELOPER_ID_APPLICATION or install your certificate."

    NOTARY_PROFILE="${NOTARY_PROFILE:-vixi-notary}"
    xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
        || fail "No notarytool keychain profile named \"$NOTARY_PROFILE\". Run: xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <id> --team-id <team>"

    echo "Signing with Developer ID: $IDENTITY"
    codesign --force --deep --options runtime --timestamp \
        --entitlements "$ENTITLEMENTS" \
        --sign "$IDENTITY" "$APP_BUNDLE"
    codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

    mkdir -p "$ROOT_DIR/dist"
    ZIP_PATH="$ROOT_DIR/dist/${APP_NAME}.zip"
    rm -f "$ZIP_PATH"
    ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

    echo "Submitting to Apple Notary Service..."
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP_BUNDLE"
    spctl --assess --type execute --verbose "$APP_BUNDLE"
    echo "Signed & notarized: $APP_BUNDLE ($(lipo -archs "$MACOS_DIR/$APP_NAME"))"
else
    echo "Applying ad-hoc signature for local execution..."
    codesign --force --deep --sign - --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
    echo "Built: $APP_BUNDLE ($(lipo -archs "$MACOS_DIR/$APP_NAME"))"
    echo "Note: This ad-hoc build is for local testing only and is NOT signed/notarized for public distribution."
fi
