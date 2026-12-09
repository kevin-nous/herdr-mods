#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds "Herdr Notch.app" (release) and signs it for this Mac only (ad hoc).
#
#   ./build.sh [<folder>]      the app goes in <folder> (default: .build/app); prints its path
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${1:-$HERE/.build/app}
command -v swift >/dev/null 2>&1 || { echo "swift is needed (xcode-select --install)" >&2; exit 1; }

cd "$HERE"
swift build -c release --product HerdrNotch >&2
BIN=$(swift build -c release --show-bin-path)/HerdrNotch

# Staged in a temp folder: a synced folder adds attributes that break the signature.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Herdr Notch.app"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/HerdrNotch"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>Herdr Notch</string>
	<key>CFBundleDisplayName</key><string>Herdr Notch</string>
	<key>CFBundleIdentifier</key><string>dev.herdr-mods.notch</string>
	<key>CFBundleExecutable</key><string>HerdrNotch</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>0.1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "codesign failed: the app still runs on this Mac" >&2

mkdir -p "$OUT"
rm -rf "$OUT/Herdr Notch.app"
cp -R "$APP" "$OUT/"
echo "$OUT/Herdr Notch.app"
