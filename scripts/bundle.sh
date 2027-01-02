#!/bin/bash
# Builds Scintora.app and its DMG for Apple Silicon, signed ad hoc. Nothing is installed.
# Usage: scripts/bundle.sh [output-folder]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; OUT="${1:-$ROOT/dist}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
VERSION="$(sed -n 's/.*number = "\([^"]*\)".*/\1/p' Sources/ScintoraCore/Version.swift)"
DMG="$OUT/Scintora-$VERSION.dmg"
[ ! -e "$DMG" ] || { echo "$DMG exists already. Give another folder or raise the version." >&2; exit 1; }

# The vendored library must be the one that was recorded when it was built.
( cd Vendor && shasum -a 256 -c GhosttyVt.sha256 >/dev/null )
swift build -c release --arch arm64 -j "${SCINTORA_BUILD_JOBS:-2}" -Xswiftc -file-prefix-map -Xswiftc "$ROOT=." 
BIN="$(swift build -c release --arch arm64 --show-bin-path)"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/scintora-bundle.XXXXXX")"; trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/disk/Scintora.app"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$STAGE/Scintora.iconset"
cp "$BIN/Scintora" "$BIN/scintora-holder" "$APP/Contents/MacOS/"
strip -S -x "$APP/Contents/MacOS/Scintora" "$APP/Contents/MacOS/scintora-holder" 2>/dev/null
"$BIN/scintora-shots" icon "$STAGE/Scintora.iconset"; iconutil -c icns "$STAGE/Scintora.iconset" -o "$APP/Contents/Resources/Scintora.icns"
cp -R LICENSE NOTICE LICENSES "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.scintora.Scintora</string>
<key>CFBundleName</key><string>Scintora</string>
<key>CFBundleExecutable</key><string>Scintora</string>
<key>CFBundleIconFile</key><string>Scintora</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSLocalNetworkUsageDescription</key><string>Scintora finds and connects to your other Macs to share terminal sessions with them. It listens so your other Macs can find this one and pair with it.</string>
<key>NSBonjourServices</key><array><string>_scintora._tcp</string></array>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>app.scintora.url</string><key>CFBundleURLSchemes</key><array><string>scintora</string></array></dict></array>
<key>NSHumanReadableCopyright</key><string>MIT License. See Resources for the licences of the parts it includes.</string>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
codesign --force --sign - --options runtime --identifier app.scintora.holder "$APP/Contents/MacOS/scintora-holder"
codesign --force --sign - --options runtime "$APP"
codesign --verify --deep --strict "$APP"
if strings -a "$APP/Contents/MacOS/"* | grep -E '/Users/[A-Za-z]' >&2; then echo "A path of the build Mac is in the app." >&2; exit 1; fi

ln -s /Applications "$STAGE/disk/Applications"
hdiutil create -quiet -volname "Scintora $VERSION" -srcfolder "$STAGE/disk" -fs HFS+ -format UDZO "$DMG"
( cd "$OUT" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256" )

