#!/bin/bash
# Signs, notarizes, and staples a release build. Requires:
#   CODESIGN_ID   "Developer ID Application: Name (TEAMID)"
#   ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_P8_PATH   App Store Connect API key
# Usage: Scripts/notarize.sh <path-to-dmg>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
DMG="${1:?usage: notarize.sh <dmg>}"
APP="$ROOT/build/GodlyPaper.app"

: "${CODESIGN_ID:?set CODESIGN_ID to your Developer ID Application identity}"
: "${ASC_KEY_ID:?}" ; : "${ASC_ISSUER_ID:?}" ; : "${ASC_KEY_P8_PATH:?}"

# Sign nested-first: Sparkle's XPC services and helpers, then the framework,
# then the app — all hardened runtime, same identity.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPARKLE" ]; then
    find "$SPARKLE/Versions/B/XPCServices" -name "*.xpc" -maxdepth 1 2>/dev/null | while read -r xpc; do
        codesign --force --options runtime --timestamp --sign "$CODESIGN_ID" "$xpc"
    done
    for helper in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app"; do
        [ -e "$helper" ] && codesign --force --options runtime --timestamp --sign "$CODESIGN_ID" "$helper"
    done
    codesign --force --options runtime --timestamp --sign "$CODESIGN_ID" "$SPARKLE"
fi
codesign --force --options runtime --timestamp --sign "$CODESIGN_ID" "$APP"
codesign --verify --deep --strict "$APP"

# Rebuild the DMG so it contains the signed app (the arg is only used to
# derive the version — always submit the freshly-built path), then notarize
# the DMG (covers the app inside) and staple both.
VERSION="$(basename "$DMG" .dmg | sed 's/^GodlyPaper-//')"
Scripts/make_dmg.sh "$VERSION"
DMG="$ROOT/build/GodlyPaper-$VERSION.dmg"
xcrun notarytool submit "$DMG" \
    --key "$ASC_KEY_P8_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
    --wait
xcrun stapler staple "$DMG"
# Stapling mutates the DMG — the published checksum must be of these bytes,
# or every Homebrew install fails on SHA256 mismatch.
shasum -a 256 "$DMG" | tee "$DMG.sha256"
xcrun stapler staple "$APP" || true
spctl -a -vv --type open --context context:primary-signature "$DMG" || true
echo "notarized: $DMG"
