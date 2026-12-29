#!/usr/bin/env bash
set -euo pipefail

# Upgrades Script Reader Studio (macOS + iOS) from sherpa-onnx v1.13.8 to GPL-free v2.0.1+
# and strips espeak-ng-data/ so both bundles are clean for Apple App Store submission.
# Usage: ./Scripts/upgrade_sherpa_v2.sh [version]   (default: v2.0.1)

VERSION="${1:-v2.0.4}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$(mktemp -d /tmp/sherpa-upgrade-XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

BASE="https://github.com/k2-fsa/sherpa-onnx/releases/download/${VERSION}"
XCFW_BASE="${BASE%/*}/xcframework"
MAC_ARCHIVE="sherpa-onnx-${VERSION}-osx-universal2-shared.tar.bz2"
IOS_ARCHIVE="sherpa-onnx-${VERSION}-ios-shared.xcframework.zip"

echo "==> Downloading ${MAC_ARCHIVE}..."
curl -fL "${BASE}/${MAC_ARCHIVE}" -o "${WORK_DIR}/${MAC_ARCHIVE}"

echo "==> Downloading ${IOS_ARCHIVE} (from xcframework release)..."
if ! curl -fL "${XCFW_BASE}/${IOS_ARCHIVE}" -o "${WORK_DIR}/${IOS_ARCHIVE}"; then
  IOS_ARCHIVE="sherpa-onnx-v2.0.1-ios-shared.xcframework.zip"
  echo "==> Falling back to ${IOS_ARCHIVE} (GPL-free v2.0.1 xcframework)..."
  curl -fL "${XCFW_BASE}/${IOS_ARCHIVE}" -o "${WORK_DIR}/${IOS_ARCHIVE}"
fi

echo "==> Extracting macOS runtime..."
mkdir -p "${WORK_DIR}/mac"
tar -xjf "${WORK_DIR}/${MAC_ARCHIVE}" -C "${WORK_DIR}/mac"
MAC_BIN="$(find "${WORK_DIR}/mac" -name "sherpa-onnx-offline-tts" -type f | head -n 1)"
MAC_LIB_DIR="$(find "${WORK_DIR}/mac" -name "lib" -type d | head -n 1)"
if [ -z "${MAC_BIN}" ] || [ -z "${MAC_LIB_DIR}" ]; then
  echo "ERROR: Could not locate sherpa-onnx-offline-tts or lib/ in ${MAC_ARCHIVE}" >&2
  exit 1
fi
rm -rf "${ROOT_DIR}/Resources/NeuralTTS/runtime/bin" "${ROOT_DIR}/Resources/NeuralTTS/runtime/lib"
mkdir -p "${ROOT_DIR}/Resources/NeuralTTS/runtime/bin" "${ROOT_DIR}/Resources/NeuralTTS/runtime/lib"
cp -R "${MAC_BIN}" "${ROOT_DIR}/Resources/NeuralTTS/runtime/bin/"
cp -R "${MAC_LIB_DIR}/"* "${ROOT_DIR}/Resources/NeuralTTS/runtime/lib/"

echo "==> Extracting iOS sherpa-onnx.xcframework..."
mkdir -p "${WORK_DIR}/ios"
unzip -q "${WORK_DIR}/${IOS_ARCHIVE}" -d "${WORK_DIR}/ios"
IOS_XC="$(find "${WORK_DIR}/ios" -maxdepth 3 -name "sherpa-onnx.xcframework" -type d | head -n 1)"
if [ -z "${IOS_XC}" ]; then
  echo "ERROR: Could not locate sherpa-onnx.xcframework in ${IOS_ARCHIVE}" >&2
  exit 1
fi
rm -rf "${ROOT_DIR}/ScriptReaderiOS/Frameworks/sherpa-onnx.xcframework"
cp -R "${IOS_XC}" "${ROOT_DIR}/ScriptReaderiOS/Frameworks/sherpa-onnx.xcframework"

echo "==> Removing GPL espeak-ng-data/ from macOS and iOS model bundles..."
rm -rf "${ROOT_DIR}/Resources/NeuralTTS/models/kokoro-multi-lang-v1_0/espeak-ng-data"
rm -rf "${ROOT_DIR}/ScriptReaderiOS/Resources/kokoro-multi-lang-v1_0/espeak-ng-data"

echo "==> Rebuilding macOS Script Reader.app..."
cd "${ROOT_DIR}"
./Scripts/build_app.sh

echo "==> Done! Both macOS and iOS are now upgraded to GPL-free sherpa-onnx ${VERSION}."
echo "    Next: Open ScriptReaderiOS.xcodeproj in Xcode, press Cmd+Shift+K (Clean), and Cmd+R to verify on iPhone."
