#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="HiZip"
VERSION="${1:-${VERSION:-}}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGNING_MODE="${SIGNING_MODE:-adhoc}"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: $0 X.Y.Z" >&2
    exit 1
fi

if [[ ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
    echo "BUILD_NUMBER must be a positive integer" >&2
    exit 1
fi

case "$SIGNING_MODE" in
    adhoc)
        SIGNING_ARGS=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="-" CODE_SIGNING_ALLOWED=YES)
        ;;
    developer-id)
        : "${DEVELOPER_ID_APPLICATION:?DEVELOPER_ID_APPLICATION is required for developer-id signing}"
        SIGNING_ARGS=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$DEVELOPER_ID_APPLICATION" CODE_SIGNING_ALLOWED=YES)
        ;;
    *)
        echo "SIGNING_MODE must be adhoc or developer-id" >&2
        exit 1
        ;;
esac

BUILD_DIR="$(pwd)/build"
DIST_DIR="$(pwd)/dist"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"

if [ ! -x "$(xcode-select -p)/usr/bin/xcodebuild" ]; then
    for candidate in /Applications/Xcode.app /Volumes/iiDisk/Applications/Xcode.app; do
        if [ -x "$candidate/Contents/Developer/usr/bin/xcodebuild" ]; then
            export DEVELOPER_DIR="$candidate/Contents/Developer"
            break
        fi
    done
fi

echo "==> Building Release"
rm -rf "$BUILD_DIR"
xcodebuild -project HiZip.xcodeproj -scheme HiZip -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    "${SIGNING_ARGS[@]}" \
    build | tail -2

echo "==> Staging"
STAGING="$BUILD_DIR/dmg-staging"
mkdir -p "$STAGING"
cp -R "$BUILD_DIR/$APP_NAME.app" "$STAGING/"

echo "==> Creating DMG"
mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH"
create-dmg \
    --skip-jenkins \
    --volname "$APP_NAME" \
    --window-size 660 420 \
    --icon-size 110 \
    --icon "$APP_NAME.app" 145 180 \
    --app-drop-link 405 180 \
    --hide-extension "$APP_NAME.app" \
    "$DMG_PATH" \
    "$STAGING/"

if [[ "$SIGNING_MODE" == "developer-id" ]]; then
    codesign --verify --deep --strict "$BUILD_DIR/$APP_NAME.app"
fi

echo "==> Done: $DMG_PATH"
