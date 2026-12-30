#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Resolvbar"
VERSION="${VERSION:-1.1.0}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CREATE_DMG=false

for arg in "$@"; do
    case "$arg" in
        --dmg) CREATE_DMG=true ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--dmg]" >&2
            exit 1
            ;;
    esac
done

# Auto-detect signing identity unless explicitly provided via SIGN_IDENTITY.
# Prefer Developer ID Application over Apple Development when both are installed.
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    DETECTED="$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" | head -n 1 | awk '{print $2}' || true)"
    if [[ -z "$DETECTED" ]]; then
        DETECTED="$(security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development" | head -n 1 | awk '{print $2}' || true)"
    fi
    if [[ -n "$DETECTED" ]]; then
        SIGN_IDENTITY="$DETECTED"
    else
        SIGN_IDENTITY="-"
    fi
fi

echo "==> Building $APP_NAME v$VERSION (SIGN_IDENTITY=$SIGN_IDENTITY)"

if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    echo "==> Generating AppIcon.icns"
    swift "$ROOT_DIR/scripts/generate_icon.swift" "$ROOT_DIR/Resources/AppIcon.icns"
fi

echo "==> Compiling release binaries"
swift build -c release --disable-sandbox

BIN_DIR="$(swift build -c release --show-bin-path)"
APP_BIN="$BIN_DIR/Resolvbar"
HELPER_BIN="$BIN_DIR/ResolvbarHelper"

if [[ ! -x "$APP_BIN" || ! -x "$HELPER_BIN" ]]; then
    echo "Error: expected binaries not found in $BIN_DIR" >&2
    exit 1
fi

echo "==> Assembling $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$APP_BUNDLE/Contents/Library/LaunchDaemons"

cp "$APP_BIN" "$APP_BUNDLE/Contents/MacOS/Resolvbar"
cp "$HELPER_BIN" "$APP_BUNDLE/Contents/MacOS/ResolvbarHelper"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Resources/com.resolvbar.helper.plist" "$APP_BUNDLE/Contents/Library/LaunchDaemons/com.resolvbar.helper.plist"

chmod 755 "$APP_BUNDLE/Contents/MacOS/Resolvbar" "$APP_BUNDLE/Contents/MacOS/ResolvbarHelper"

echo "==> Code signing"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "    Note: Using ad-hoc signature (-). App runs in Touch ID / Admin fallback mode."
    echo "    Sign with a free Apple Development certificate to enable the zero-prompt privileged helper."
    codesign --force --sign - --identifier "com.resolvbar.helper" "$APP_BUNDLE/Contents/MacOS/ResolvbarHelper"
    codesign --force --sign - --identifier "com.resolvbar.app" "$APP_BUNDLE"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
        --identifier "com.resolvbar.helper" "$APP_BUNDLE/Contents/MacOS/ResolvbarHelper"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
        --identifier "com.resolvbar.app" "$APP_BUNDLE"
fi

codesign --verify --deep --strict "$APP_BUNDLE"
echo "==> Verified signature: $APP_BUNDLE"

if [[ "$CREATE_DMG" == true ]]; then
    DMG_NAME="$APP_NAME-$VERSION.dmg"
    DMG_PATH="$BUILD_DIR/$DMG_NAME"
    STAGING_DIR="$(mktemp -d)"
    trap 'rm -rf "$STAGING_DIR"' EXIT

    cp -R "$APP_BUNDLE" "$STAGING_DIR/"
    ln -s /Applications "$STAGING_DIR/Applications"

    rm -f "$DMG_PATH" "$DMG_PATH.sha256"
    echo "==> Creating disk image $DMG_PATH"
    hdiutil create -volname "$APP_NAME" \
        -srcfolder "$STAGING_DIR" \
        -ov -format UDZO \
        "$DMG_PATH" >/dev/null

    (cd "$BUILD_DIR" && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256")
    echo "==> Created $DMG_PATH and $DMG_PATH.sha256"
    cat "$DMG_PATH.sha256"
fi

echo "==> Done!"
