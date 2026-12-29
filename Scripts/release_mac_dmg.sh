#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

export NOTARY_PROFILE="${NOTARY_PROFILE:-script-reader-notary}"

if [[ -z "${CODESIGN_IDENTITY:-}" ]]; then
    DETECTED_ID="$(security find-identity -v -p codesigning | grep -m1 'Developer ID Application:' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
    if [[ -z "$DETECTED_ID" ]]; then
        echo "ERROR: No valid 'Developer ID Application' certificate found in your Keychain." >&2
        echo "Run: security find-identity -v -p codesigning" >&2
        exit 1
    fi
    export CODESIGN_IDENTITY="$DETECTED_ID"
fi

echo "==> Using Developer ID certificate:"
echo "    $CODESIGN_IDENTITY"

echo "==> Verifying notarytool Keychain profile '$NOTARY_PROFILE'..."
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null
echo "    notarytool profile verified."

export STUDIO_BUILD_FOLDER="${STUDIO_BUILD_FOLDER:-Release-$(date +%Y%m%d-%H%M%S)}"
echo "==> Building into isolated folder: build/$STUDIO_BUILD_FOLDER (previous builds untouched)"

"$SCRIPT_DIR/build_app.sh"
STUDIO_AUDIO_TEST=1 "$SCRIPT_DIR/smoke_test.sh"
"$SCRIPT_DIR/package_dmg.sh"

APP_BUNDLE="$PROJECT_DIR/build/$STUDIO_BUILD_FOLDER/Script Reader.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")
DMG_OUT="$PROJECT_DIR/build/$STUDIO_BUILD_FOLDER/Script-Reader-Studio-${VERSION}.dmg"

echo "==> Checking Gatekeeper assessment on notarized DMG..."
spctl -a -t open --context context:primary-signature -v "$DMG_OUT"

echo ""
echo "==> Release complete! Upload this single file to GitHub Releases:"
echo "    $DMG_OUT"
