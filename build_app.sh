#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
swift build -c release

APP_NAME="End4Mac"
BUILD_DIR=".build/release"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BUILD_DIR}/${APP_NAME}" "${MACOS_DIR}/${APP_NAME}"

cp Resources/Info.plist "${CONTENTS}/Info.plist"
cp Resources/*.png "${RESOURCES_DIR}/" 2>/dev/null || true
codesign --force --deep -s - "${APP_BUNDLE}"

echo "Built ${APP_BUNDLE}"
