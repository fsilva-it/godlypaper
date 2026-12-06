#!/bin/bash
# Local release driver (CI mirrors this in release.yml):
#   VERSION=0.1.0 SPARKLE_PUBLIC_ED_KEY=… CODESIGN_ID=… ASC_… Scripts/release.sh
# Without signing env vars it produces an UNSIGNED dev DMG (ad-hoc).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="${VERSION:?set VERSION (e.g. 0.1.0)}"

Scripts/test.sh
VERSION="$VERSION" Scripts/build_app.sh release
Scripts/make_dmg.sh "$VERSION"

if [ -n "${CODESIGN_ID:-}" ]; then
    Scripts/notarize.sh "build/GodlyPaper-$VERSION.dmg"
else
    echo "CODESIGN_ID not set — DMG is ad-hoc signed (dev only, Gatekeeper will block distribution)"
fi

if [ -n "${SPARKLE_PRIVATE_KEY_PATH:-}" ]; then
    SIGN_UPDATE="$(find "$ROOT/.build" -path "*artifacts*Sparkle*/bin/sign_update" 2>/dev/null | head -1)"
    [ -n "$SIGN_UPDATE" ] && "$SIGN_UPDATE" --ed-key-file "$SPARKLE_PRIVATE_KEY_PATH" "build/GodlyPaper-$VERSION.dmg"
fi
echo "release artifacts in build/"
