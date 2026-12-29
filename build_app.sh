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
FRAMEWORKS_DIR="${CONTENTS}/Frameworks"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${FRAMEWORKS_DIR}"

cp "${BUILD_DIR}/${APP_NAME}" "${MACOS_DIR}/${APP_NAME}"

cp Resources/Info.plist "${CONTENTS}/Info.plist"
cp Resources/*.png "${RESOURCES_DIR}/" 2>/dev/null || true
# Rubik (SIL OFL) — the typeface used by the end4 desktop reference.
mkdir -p "${RESOURCES_DIR}/Fonts"
cp Resources/Fonts/*.ttf Resources/Fonts/OFL.txt "${RESOURCES_DIR}/Fonts/"

# Now playing helper: loaded into /usr/bin/perl (an Apple-signed process) so
# MediaRemote answers with the real title, artist, position, artwork and
# controls on macOS 15.4 and later.
cp Resources/NowPlaying/now-playing.pl "${RESOURCES_DIR}/now-playing.pl"
clang -dynamiclib -fobjc-arc -fblocks -O2 -framework Foundation -framework CoreFoundation \
    Resources/NowPlaying/End4MacNowPlaying.m \
    -o "${FRAMEWORKS_DIR}/libEnd4MacNowPlaying.dylib"

# Sign with a stable identity when one is available (END4MAC_SIGN_IDENTITY or
# the first valid codesigning identity) so macOS privacy permissions such as
# Location Services and Bluetooth stay granted across rebuilds. Ad-hoc signing
# changes the code requirement every build and resets those permissions.
SIGN_IDENTITY="${END4MAC_SIGN_IDENTITY:-}"
if [ -z "${SIGN_IDENTITY}" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk '/valid identities/ {next} /^[[:space:]]*[0-9]+\)/ {print $2; exit}')"
fi
if [ -n "${SIGN_IDENTITY}" ]; then
    codesign --force --deep -s "${SIGN_IDENTITY}" "${APP_BUNDLE}"
else
    codesign --force --deep -s - "${APP_BUNDLE}"
fi

echo "Built ${APP_BUNDLE}"
