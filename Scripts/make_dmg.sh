#!/bin/bash
# Wraps build/GodlyPaper.app into a distributable DMG (hdiutil only — no
# extra tooling). Usage: Scripts/make_dmg.sh [version]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-dev}"
APP="$ROOT/build/GodlyPaper.app"
DMG="$ROOT/build/GodlyPaper-$VERSION.dmg"
STAGE="$ROOT/build/dmg-stage"

[ -d "$APP" ] || { echo "run Scripts/build_app.sh first" >&2; exit 1; }
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "GodlyPaper" -srcfolder "$STAGE" -ov -format UDZO "$DMG" -quiet
rm -rf "$STAGE"
shasum -a 256 "$DMG" | tee "$DMG.sha256"
echo "DMG: $DMG"
