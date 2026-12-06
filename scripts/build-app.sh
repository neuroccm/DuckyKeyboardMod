#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DuckyKeyboardMod"
BUILD_DIR="${ROOT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
BUILD_NUM_FILE="${ROOT_DIR}/Resources/build-number.txt"
INFO_PLIST="${ROOT_DIR}/Resources/Info.plist"
MODULE_CACHE="${TMPDIR:-/tmp}/ducky-clang-module-cache"

# Auto-increment build number on every build
CURRENT_BUILD=0
if [[ -f "${BUILD_NUM_FILE}" ]]; then
    CURRENT_BUILD="$(tr -dc '0-9' < "${BUILD_NUM_FILE}")"
    CURRENT_BUILD="${CURRENT_BUILD:-0}"
fi
NEXT_BUILD=$((CURRENT_BUILD + 1))
echo "${NEXT_BUILD}" > "${BUILD_NUM_FILE}"

# Update CFBundleVersion in Resources/Info.plist so version metadata stays in sync
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${NEXT_BUILD}" "${INFO_PLIST}"
SHORT_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST}")"

echo "==> Building ${APP_NAME} v${SHORT_VERSION} (Build ${NEXT_BUILD}) [release]..."
mkdir -p "${BUILD_DIR}" "${MODULE_CACHE}"
CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" \
    swift build --package-path "${ROOT_DIR}" -c release --disable-sandbox \
    -Xswiftc -module-cache-path -Xswiftc "${MODULE_CACHE}"

BIN_PATH="$(CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" swift build --package-path "${ROOT_DIR}" -c release --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
    echo "Error: Built executable not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"
cp "${INFO_PLIST}" "${CONTENTS_DIR}/Info.plist"
cp "${ROOT_DIR}/Resources/AboutGraphic.png" "${RESOURCES_DIR}/AboutGraphic.png"

echo "==> Generating multi-resolution AppIcon.icns..."
swift -module-cache-path "${MODULE_CACHE}" \
    "${ROOT_DIR}/scripts/make-icns.swift" \
    "${ROOT_DIR}/Resources/AppIconSource.png" \
    "${RESOURCES_DIR}/AppIcon.icns"

echo "==> Ad-hoc code signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "==> Done! Built and signed v${SHORT_VERSION} (Build ${NEXT_BUILD}):"
echo "    ${APP_BUNDLE}"
