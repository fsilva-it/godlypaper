#!/bin/bash
# Builds GodlyPaper.app from the SPM executable — no Xcode required, only the
# Command Line Tools. Output: build/GodlyPaper.app (ad-hoc signed).
# Usage: Scripts/build_app.sh [debug|release]   (default: release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/GodlyPaper.app"
VERSION="${VERSION:-0.1.0}"
# Monotonic build number so macOS treats each build as an upgrade, not a twin.
BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || date +%Y%m%d%H%M%S)"

cd "$ROOT"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/GodlyPaperApp"
# Resource bundles + Sparkle.framework always come from the native build dir
# (the lipo'd binary below lives elsewhere).
BINDIR="$(dirname "$BIN")"

# UNIVERSAL=1: cross-compile the other slice per-triple and lipo them —
# works with bare Command Line Tools (the --arch a --arch b form needs the
# full Xcode's xcbuild).
if [ "${UNIVERSAL:-0}" = "1" ]; then
    NATIVE_ARCH="$(uname -m)"
    OTHER_ARCH=$([ "$NATIVE_ARCH" = "arm64" ] && echo x86_64 || echo arm64)
    swift build -c "$CONFIG" --triple "$OTHER_ARCH-apple-macosx14.0"
    OTHER_BIN="$ROOT/.build/$OTHER_ARCH-apple-macosx/$CONFIG/GodlyPaperApp"
    FAT_BIN="$ROOT/build/GodlyPaperApp-universal"
    mkdir -p "$ROOT/build"
    lipo -create "$BIN" "$OTHER_BIN" -output "$FAT_BIN"
    BIN="$FAT_BIN"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GodlyPaper"

# SPM target resources (e.g. WebRenderer's we-shim.js) live in per-target
# bundles next to the binary; Bundle.module finds them in Contents/Resources.
find "$BINDIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$APP/Contents/Resources/" \;

# App icon
if [ -f "$ROOT/Assets/AppIcon.icns" ]; then
    cp "$ROOT/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Sparkle ships as a binary framework; embed it and point the executable at
# Contents/Frameworks.
if [ -d "$BINDIR/Sparkle.framework" ]; then
    mkdir -p "$APP/Contents/Frameworks"
    cp -R "$BINDIR/Sparkle.framework" "$APP/Contents/Frameworks/"
    install_name_tool -add_rpath "@executable_path/../Frameworks" \
        "$APP/Contents/MacOS/GodlyPaper" 2>/dev/null || true
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>GodlyPaper</string>
	<key>CFBundleIdentifier</key>
	<string>app.godlypaper.GodlyPaper</string>
	<key>CFBundleName</key>
	<string>GodlyPaper</string>
	<key>CFBundleDisplayName</key>
	<string>GodlyPaper</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>${BUILD_NUMBER}</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>GPL-3.0 — https://github.com/fsilva-it/godlypaper</string>
$(if [ -n "${SPARKLE_PUBLIC_ED_KEY:-}" ]; then cat <<SPARKLE
	<key>SUFeedURL</key>
	<string>${SPARKLE_FEED_URL:-https://fsilva-it.github.io/godlypaper/appcast.xml}</string>
	<key>SUPublicEDKey</key>
	<string>${SPARKLE_PUBLIC_ED_KEY}</string>
	<key>SUEnableAutomaticChecks</key>
	<true/>
SPARKLE
fi)
</dict>
</plist>
PLIST

# Ad-hoc by default; set CODESIGN_ID to a stable identity (self-signed cert
# or Developer ID) so TCC grants survive rebuilds — with "-", every rebuild is
# a brand-new identity to macOS. release.yml signs with Developer ID.
codesign --force --sign "${CODESIGN_ID:--}" "$APP"

echo "Built: $APP"
