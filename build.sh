#!/bin/zsh
# Build "Browser Choice.app" and install it in ~/Applications.
set -e
cd "$(dirname "$0")"
BUILD="${TMPDIR:-/tmp}/BrowserChoiceBuild"
APP="$BUILD/Browser Choice.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 \
  -framework Cocoa -framework SwiftUI \
  Sources/main.swift -o "$APP/Contents/MacOS/BrowserChoice"
cp Info.plist "$APP/Contents/Info.plist"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/"
xattr -cr "$APP"
IDENTITY="Browser Choice Local Signing"
if security find-identity -p codesigning | grep -q "$IDENTITY"; then
  codesign --force --deep --sign "$IDENTITY" "$APP"
else
  echo "WARNING: no local certificate, ad-hoc signing (Full Disk Access will reset)"
  codesign --force --deep --sign - "$APP"
fi
mkdir -p ~/Applications
pkill -x BrowserChoice || true
rm -rf ~/Applications/"Browser Choice.app"
ditto --norsrc "$APP" ~/Applications/"Browser Choice.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f ~/Applications/"Browser Choice.app"
echo "OK: ~/Applications/Browser Choice.app"
