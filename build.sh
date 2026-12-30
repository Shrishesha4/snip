#!/bin/bash
# Builds build/Snip.app, and with "release" also build/Snip-<version>.zip. Needs only Apple's command line tools.
set -euo pipefail
cd "$(dirname "$0")"
version=1.0.0-beta.1
app=build/Snip.app
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -Osize -whole-module-optimization -target arm64-apple-macosx15.2 -Xlinker -dead_strip Sources/*.swift -o "$app/Contents/MacOS/Snip" 2>&1
strip -x "$app/Contents/MacOS/Snip"
cp Icon.icns LICENSE "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>fyi.shesha.snip</string>
  <key>CFBundleName</key><string>Snip</string>
  <key>CFBundleExecutable</key><string>Snip</string>
  <key>CFBundleIconFile</key><string>Icon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.2</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Snip adds your voice to screen recordings when you choose Microphone in its menu.</string>
</dict></plist>
PLIST
# With a certificate from ./certificate.sh every build counts as the same app and keeps its screen recording permission.
own="$HOME/Library/Application Support/snip-signing"
if [ -f "$own/certificate" ]; then
    security unlock-keychain -p "$(cat "$own/password")" "$own/snip.keychain-db"
    codesign --force --timestamp=none --keychain "$own/snip.keychain-db" --sign "$(cat "$own/certificate")" "$app" 2>/dev/null
    how="signed with this Mac's certificate"
else
    codesign --force --sign - "$app" 2>/dev/null
    how="signed for this build only, so macOS will ask for the permission again"
fi
codesign --verify --strict "$app"
echo "built $app ($(du -sh "$app" | cut -f1 | tr -d ' ')), $how"
if [ "${1:-}" = release ]; then
    zip="build/Snip-$version.zip"
    rm -f "$zip" && ditto -c -k --norsrc --keepParent "$app" "$zip"
    echo "packed $zip ($(shasum -a 256 "$zip" | cut -d' ' -f1))"
fi
