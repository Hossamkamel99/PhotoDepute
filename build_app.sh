#!/bin/bash
# Builds Photo Dedupe and assembles build/Photo Dedupe.app
#
#   ./build_app.sh                 native architecture, not sandboxed
#   UNIVERSAL=1 ./build_app.sh     Apple Silicon + Intel binary
#   SANDBOX=1   ./build_app.sh     enable the App Sandbox entitlements
#   CONFIG=debug ./build_app.sh    debug build
#
# Requires Xcode (or the Xcode Command Line Tools) on macOS 13 or later.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${CONFIG:-release}"
ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then ARCH_FLAGS=(--arch arm64 --arch x86_64); fi

echo "▸ Building ($CONFIG)…"
swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/Photo Dedupe.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/PhotoDedupe" "$APP/Contents/MacOS/PhotoDedupe"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "▸ Signing (ad-hoc)…"
if [[ "${SANDBOX:-0}" == "1" ]]; then
  codesign --force --sign - --entitlements Resources/PhotoDedupe.entitlements "$APP"
else
  codesign --force --sign - "$APP"
fi

echo "✔ Done: $APP"
echo "  Run it with:  open \"$APP\""
echo "  Install with: cp -R \"$APP\" /Applications/"
