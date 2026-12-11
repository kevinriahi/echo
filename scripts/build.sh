#!/bin/bash
# Builds Echo.app into build/. With --install, also replaces ~/Applications/Echo.app.
# Set SIGN_IDENTITY to a "Developer ID Application" certificate to sign for distribution;
# otherwise the app is signed for this Mac only (ad hoc).
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Echo.app
IDENTITY="${SIGN_IDENTITY:--}"

rm -rf "$APP" build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$APP/Contents/MacOS/Echo"
cp Info.plist "$APP/Contents/Info.plist"
swift tools/make_icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Hardened runtime with only the mic and calendar entitlements.
codesign --force --options runtime --timestamp=none --entitlements Echo.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"

echo "Built: $APP"
[[ "${1:-}" == "--install" ]] || exit 0

pkill -x Echo 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Echo.app"
cp -R "$APP" "$HOME/Applications/Echo.app"
echo "Installed: $HOME/Applications/Echo.app"
