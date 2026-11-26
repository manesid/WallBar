#!/bin/sh
# Builds WallBar.app and installs it to ~/Applications.
set -e
cd "$(dirname "$0")"
APP=build/WallBar.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 main.swift -o "$APP/Contents/MacOS/WallBar"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>WallBar</string>
  <key>CFBundleIdentifier</key><string>local.wallbar</string>
  <key>CFBundleExecutable</key><string>WallBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign -s - --force "$APP"
# Quit first: replacing a running app's bundle leaves that copy unresponsive.
pkill -x WallBar 2>/dev/null && sleep 1
rm -rf ~/Applications/WallBar.app && cp -R "$APP" ~/Applications/
open ~/Applications/WallBar.app
echo "Installed and restarted ~/Applications/WallBar.app"
