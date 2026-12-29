#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Script Reader"
EXECUTABLE_NAME="ScriptReaderApp"
BUILD_DIR="${ROOT_DIR}/build/${STUDIO_BUILD_FOLDER:-.}"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
if [[ -n "${STUDIO_BUILD_FOLDER:-}" && ! "${STUDIO_BUILD_FOLDER}" =~ ^[[:alnum:]][[:alnum:]_.-]*$ ]]; then
    echo "Choose one build folder name under build/." >&2
    exit 1
fi
STAGE_DIR="$(mktemp -d /tmp/ScriptReaderBuild.XXXXXXXX)"
STAGE_BUNDLE="${STAGE_DIR}/${APP_NAME}.app"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

cd "${ROOT_DIR}"

SWIFTPM_FLAGS=(
    --disable-sandbox
    --cache-path /tmp/swiftpm-cache
    --config-path /tmp/swiftpm-config
    --security-path /tmp/swiftpm-security
)

echo "==> Building release binary (arm64)..."
swift build -c release --arch arm64 "${SWIFTPM_FLAGS[@]}"

BIN_DIR="$(swift build -c release --arch arm64 "${SWIFTPM_FLAGS[@]}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${EXECUTABLE_NAME}"

if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: Built executable not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "==> Assembling ${APP_NAME}.app in clean staging dir..."
mkdir -p "${STAGE_BUNDLE}/Contents/MacOS" "${STAGE_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${STAGE_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
chmod +x "${STAGE_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${STAGE_BUNDLE}/Contents/Info.plist"
printf "APPL????" > "${STAGE_BUNDLE}/Contents/PkgInfo"

if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${STAGE_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

if [[ -f "${ROOT_DIR}/Resources/PrivacyInfo.xcprivacy" ]]; then
    cp "${ROOT_DIR}/Resources/PrivacyInfo.xcprivacy" "${STAGE_BUNDLE}/Contents/Resources/PrivacyInfo.xcprivacy"
fi

if [[ -d "${ROOT_DIR}/Resources/NeuralTTS" ]]; then
    echo "==> Bundling local Neural TTS runtime & Kokoro-82M model..."
    ditto --norsrc --noextattr "${ROOT_DIR}/Resources/NeuralTTS" "${STAGE_BUNDLE}/Contents/Resources/NeuralTTS"
fi

echo "==> Signing ${APP_NAME}.app with identity '${SIGN_IDENTITY}'..."
find "${STAGE_BUNDLE}" -name '._*' -delete
find "${STAGE_BUNDLE}" -name '.DS_Store' -delete
xattr -cr "${STAGE_BUNDLE}"

SIGN_FLAGS=(--force --sign "${SIGN_IDENTITY}")
if [[ "${SIGN_IDENTITY}" == "-" ]]; then
    SIGN_FLAGS+=(--timestamp=none)
else
    SIGN_FLAGS+=(--options runtime --timestamp)
fi

if [[ -d "${STAGE_BUNDLE}/Contents/Resources/NeuralTTS/runtime" ]]; then
    for dylib in "${STAGE_BUNDLE}/Contents/Resources/NeuralTTS/runtime/lib/"*.dylib; do
        if [[ -f "${dylib}" ]]; then
            codesign "${SIGN_FLAGS[@]}" "${dylib}"
        fi
    done
    if [[ -f "${STAGE_BUNDLE}/Contents/Resources/NeuralTTS/runtime/bin/sherpa-onnx-offline-tts" ]]; then
        codesign "${SIGN_FLAGS[@]}" \
            "${STAGE_BUNDLE}/Contents/Resources/NeuralTTS/runtime/bin/sherpa-onnx-offline-tts"
    fi
fi

codesign "${SIGN_FLAGS[@]}" \
    --entitlements "${ROOT_DIR}/Resources/ScriptReader.entitlements" \
    "${STAGE_BUNDLE}"

codesign --verify --deep --strict --verbose=2 "${STAGE_BUNDLE}"

echo "==> Installing signed bundle to ${APP_BUNDLE}..."
mkdir -p "${BUILD_DIR}"
INSTALL_DIR="$(mktemp -d "${BUILD_DIR}/.install.XXXXXXXX")"
ditto --norsrc --noextattr "${STAGE_BUNDLE}" "${INSTALL_DIR}/${APP_NAME}.app"
codesign --verify "${INSTALL_DIR}/${APP_NAME}.app"
if [[ -e "${APP_BUNDLE}" ]]; then
    mv "${APP_BUNDLE}" "${INSTALL_DIR}/Previous.app"
fi
if ! mv "${INSTALL_DIR}/${APP_NAME}.app" "${APP_BUNDLE}"; then
    [[ ! -e "${INSTALL_DIR}/Previous.app" ]] || mv "${INSTALL_DIR}/Previous.app" "${APP_BUNDLE}"
    exit 1
fi
rm -rf "${INSTALL_DIR}"
rm -rf "${STAGE_DIR}"

echo "==> Done! App bundle ready at:"
echo "    ${APP_BUNDLE}"
