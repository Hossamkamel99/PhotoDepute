#!/bin/bash
# One-step update: builds Photo Dedupe, replaces the copy in /Applications and opens it.
#
#   ./install.sh                 normal update
#   UNIVERSAL=1 ./install.sh     Apple Silicon + Intel build
#
# Your scan history, settings and fingerprint cache are NOT touched.
set -euo pipefail
cd "$(dirname "$0")"

echo "▸ Building the new version…"
./build_app.sh

APP="build/Photo Dedupe.app"
DEST="/Applications/Photo Dedupe.app"

echo "▸ Closing the running app (if any)…"
osascript -e 'tell application "Photo Dedupe" to quit' >/dev/null 2>&1 || true
sleep 1

echo "▸ Installing into /Applications…"
rm -rf "$DEST"
cp -R "$APP" "$DEST"
touch "$DEST"                       # makes Finder/Dock notice the new icon
killall Dock >/dev/null 2>&1 || true

echo "✔ Updated. Opening Photo Dedupe…"
open "$DEST"
