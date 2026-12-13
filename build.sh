#!/bin/zsh
# Builds OnOn.app and installs it to /Applications.
#   ./build.sh               build + install + relaunch
#   ./build.sh --no-install  build only (into .build/OnOn.app)
set -e
cd "$(dirname "$0")"
swift build -c release
APP=".build/OnOn.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/OnOn "$APP/Contents/MacOS/OnOn"
TMP=$(mktemp -d)
swift Scripts/make_icon.swift "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>OnOn</string>
  <key>CFBundleDisplayName</key><string>OnOn</string>
  <key>CFBundleIdentifier</key><string>com.student.onon</string>
  <key>CFBundleExecutable</key><string>OnOn</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>OnOn reads the link and time of the video in your browser tab to float it.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>com.student.onon</string>
    <key>CFBundleURLSchemes</key><array><string>onon</string></array>
  </dict></array>
</dict></plist>
PLIST
# Sign with the local "OnOn Local Signing" certificate when it exists, so macOS keeps the
# Screen Recording / Accessibility permissions across rebuilds; fall back to ad-hoc.
ID=$(security find-identity -p codesigning 2>/dev/null | awk '/"OnOn Local Signing"/ {print $2; exit}')
codesign --force --deep --sign "${ID:--}" "$APP"
echo "✓ Built $(pwd)/$APP"

if [[ "$1" != "--no-install" ]]; then
  pkill -x OnOn 2>/dev/null || true
  sleep 0.5
  rm -rf /Applications/OnOn.app
  ditto "$APP" /Applications/OnOn.app
  echo "✓ Installed /Applications/OnOn.app"
  open /Applications/OnOn.app
fi
