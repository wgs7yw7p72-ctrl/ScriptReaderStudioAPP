#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_BUNDLE="$PROJECT_DIR/build/${STUDIO_BUILD_FOLDER:-.}/Script Reader.app"

echo "==> [1/4] Running Swift unit tests..."
cd "$PROJECT_DIR"
swift test --disable-sandbox \
    --cache-path /tmp/swiftpm-cache \
    --config-path /tmp/swiftpm-config \
    --security-path /tmp/swiftpm-security

echo "==> [2/4] Verifying app bundle & Info.plist..."
test -d "$APP_BUNDLE"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")
echo "    Bundle version: $VERSION"

echo "==> [3/4] Verifying code signature..."
codesign --verify --verbose "$APP_BUNDLE"

echo "==> [4/4] Verifying 100% offline entitlements (zero network client)..."
ENTITLEMENTS=$(codesign -d --entitlements :- "$APP_BUNDLE" 2>&1 || true)
if echo "$ENTITLEMENTS" | grep -q "com.apple.security.network.client"; then
    echo "ERROR: Unexpected network entitlement detected!" >&2
    exit 1
fi
if ! echo "$ENTITLEMENTS" | grep -q "com.apple.security.device.audio-input"; then
    echo "ERROR: Missing microphone audio-input entitlement!" >&2
    exit 1
fi

echo "==> All smoke checks passed for Script Reader Studio v$VERSION!"
