#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
WORK=$(mktemp -d "${TMPDIR:-/tmp}/hovrly-build.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/hovrly-swift.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Hovrly "$APP/Contents/MacOS/Hovrly"
strip "$APP/Contents/MacOS/Hovrly" 2>/dev/null || true
cp Sources/Hovrly/Resources/Cities.json "$APP/Contents/Resources/"
cp Sources/Hovrly/Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Hovrly</string>
    <key>CFBundleIdentifier</key><string>com.hovrly.swift</string>
    <key>CFBundleName</key><string>Hovrly</string>
    <key>CFBundleDisplayName</key><string>Hovrly</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleVersion</key><string>3.0.0</string>
    <key>CFBundleShortVersionString</key><string>3.0.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force -s - "$APP"
codesign --verify --strict "$APP"
hdiutil create -volname "Hovrly" -srcfolder "$APP" -format UDZO "$WORK/hovrly-swift.dmg"
# Do not replace previous artifacts until build, signing and image creation succeed.
if [ -e hovrly-swift.app ]; then mv hovrly-swift.app "$WORK/previous.app"; fi
if ! mv "$APP" hovrly-swift.app; then
    if [ -e "$WORK/previous.app" ]; then mv "$WORK/previous.app" hovrly-swift.app; fi
    exit 1
fi
mv -f "$WORK/hovrly-swift.dmg" hovrly-swift.dmg
echo "Done: hovrly-swift.app, hovrly-swift.dmg"
