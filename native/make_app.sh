#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+$ ]] || { echo "Expected major.minor version" >&2; exit 1; }
swift build -c release
WORK=$(mktemp -d "${TMPDIR:-/tmp}/hovrly-build.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
NAME=Howrly-Remaster
APP="$WORK/$NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Hovrly "$APP/Contents/MacOS/$NAME"
strip "$APP/Contents/MacOS/$NAME" 2>/dev/null || true
cp Sources/Hovrly/Resources/Cities.json "$APP/Contents/Resources/"
cp Sources/Hovrly/Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Howrly-Remaster</string>
    <key>CFBundleIdentifier</key><string>com.hovrly.swift</string>
    <key>CFBundleName</key><string>Howrly-Remaster</string>
    <key>CFBundleDisplayName</key><string>Howrly-Remaster</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force -s - "$APP"
codesign --verify --strict "$APP"
hdiutil create -volname "$NAME" -srcfolder "$APP" -format UDZO "$WORK/$NAME.dmg"
# Do not replace previous artifacts until build, signing and image creation succeed.
if [ -e "$NAME.app" ]; then mv "$NAME.app" "$WORK/previous.app"; fi
if ! mv "$APP" "$NAME.app"; then
    if [ -e "$WORK/previous.app" ]; then mv "$WORK/previous.app" "$NAME.app"; fi
    exit 1
fi
mv -f "$WORK/$NAME.dmg" "$NAME.dmg"
echo "Done: $NAME.app, $NAME.dmg"
