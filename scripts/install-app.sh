#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/build/DuckyKeyboardMod.app"
DEST="/Applications/DuckyKeyboardMod.app"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    "${ROOT_DIR}/scripts/build-app.sh"
fi

echo "==> Installing to ${DEST}..."
rm -rf "${DEST}"
cp -R "${APP_BUNDLE}" "${DEST}"

echo "==> Launching Ducky Mac Mapper..."
open "${DEST}"
