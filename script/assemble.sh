#!/usr/bin/env bash
# Shared app layout for debug and release. Run from the package root.
set -euo pipefail
BUILD_BINARY=$1
RESOURCE_BUNDLE=$2
APP_BUNDLE=$3
IDENTITY=${4:--}
BUILD_NUMBER=${BUILD_NUMBER:-1}
VERSION=$(cat VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.-]+)?$ && "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]] || {
  echo "Invalid VERSION or BUILD_NUMBER" >&2
  exit 1
}
APP_NAME="FocusDesk"
BUNDLE_ID="local.wl.FocusDesk"
MIN_SYSTEM_VERSION="14.0"

APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"

mkdir -p "$APP_MACOS"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"

mkdir -p "$APP_CONTENTS/Resources" ".build/FocusDesk.iconset"
cp LICENSE "$APP_CONTENTS/Resources/LICENSE"
# Bundle.module looks for the SwiftPM resource bundle inside the app's resources.
ditto "$RESOURCE_BUNDLE" "$APP_CONTENTS/Resources/FocusDesk_FocusDesk.bundle"
swift script/Icon.swift
iconutil -c icns .build/FocusDesk.iconset -o "$APP_CONTENTS/Resources/FocusDesk.icns"

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIconFile</key>
  <string>FocusDesk.icns</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundleVersion</key>
  <string>$BUILD_NUMBER</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION%%-*}</string>
  <key>FocusDeskVersion</key>
  <string>$VERSION</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

# Seal the assembled local bundle, including its Info.plist and icon.
plutil -lint "$INFO_PLIST"
if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP_BUNDLE"
else
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP_BUNDLE"
fi
codesign --verify --strict "$APP_BUNDLE"
