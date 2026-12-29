#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build/${STUDIO_BUILD_FOLDER:-.}"
APP_BUNDLE="$BUILD_DIR/Script Reader.app"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

if [ ! -d "$APP_BUNDLE" ]; then
    echo "==> App bundle not found at $APP_BUNDLE; building first..."
    "$SCRIPT_DIR/build_app.sh"
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")
DMG_STAGING="$(mktemp -d /tmp/ScriptReaderDMG.XXXXXXXX)"
DMG_OUT="$BUILD_DIR/Script-Reader-Studio-${VERSION}.dmg"

cleanup() {
    rm -rf "$DMG_STAGING"
}
trap cleanup EXIT

echo "==> Staging DMG layout for Script Reader Studio v${VERSION}..."
ditto --norsrc --noextattr "$APP_BUNDLE" "$DMG_STAGING/Script Reader.app"
ln -s /Applications "$DMG_STAGING/Applications"

echo "==> Creating compressed DMG at $DMG_OUT..."
rm -f "$DMG_OUT"
hdiutil create \
    -volname "Script Reader Studio" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_OUT"

if [[ "$SIGN_IDENTITY" != "-" ]]; then
    echo "==> Signing DMG with '$SIGN_IDENTITY'..."
    codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_OUT"
    codesign --verify --verbose=2 "$DMG_OUT"
fi

if [[ -n "$NOTARY_PROFILE" ]]; then
    echo "==> Submitting DMG to Apple Notary Service (profile: $NOTARY_PROFILE)..."
    xcrun notarytool submit "$DMG_OUT" --keychain-profile "$NOTARY_PROFILE" --wait
    echo "==> Stapling notarization ticket to DMG..."
    xcrun stapler staple "$DMG_OUT"
    xcrun stapler validate "$DMG_OUT"
fi

echo "==> Done! Single-file installer ready at:"
echo "    $DMG_OUT"
