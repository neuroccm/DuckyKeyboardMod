#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DuckyKeyboardMod"
BUILD_DIR="${ROOT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
STAGING_DIR="${BUILD_DIR}/dmg-staging"
INFO_PLIST="${APP_BUNDLE}/Contents/Info.plist"

SKIP_BUILD=false
DEST_PATH="${BUILD_DIR}/${APP_NAME}.dmg"

for arg in "$@"; do
    case "${arg}" in
        --skip-build)
            SKIP_BUILD=true
            ;;
        --desktop)
            DEST_PATH="${HOME}/Desktop/${APP_NAME}.dmg"
            ;;
        *)
            DEST_PATH="${arg}"
            ;;
    esac
done

if [[ "${SKIP_BUILD}" == "false" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "Error: App bundle not found at ${APP_BUNDLE}" >&2
    exit 1
fi

SHORT_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST}")"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "${INFO_PLIST}")"
VOLUME_NAME="Ducky Mac Mapper ${SHORT_VERSION} (b${BUILD_NUM})"
TEMP_DMG="${BUILD_DIR}/${APP_NAME}.dmg"

echo "==> Packaging DMG installer (${VOLUME_NAME})..."
rm -rf "${STAGING_DIR}" "${TEMP_DMG}"
mkdir -p "${STAGING_DIR}"

cp -R "${APP_BUNDLE}" "${STAGING_DIR}/"
ln -s /Applications "${STAGING_DIR}/Applications"

hdiutil create \
    -volname "${VOLUME_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${TEMP_DMG}"

rm -rf "${STAGING_DIR}"

if [[ "${DEST_PATH}" != "${TEMP_DMG}" ]]; then
    mkdir -p "$(dirname "${DEST_PATH}")"
    cp -f "${TEMP_DMG}" "${DEST_PATH}"
fi

echo "==> DMG ready:"
echo "    Workspace: ${TEMP_DMG}"
if [[ "${DEST_PATH}" != "${TEMP_DMG}" ]]; then
    echo "    Output:    ${DEST_PATH}"
fi
