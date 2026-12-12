#!/bin/bash
# Builds Void.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"

APP="Void.app"
BUILD="build"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD"

# One app for Apple-chip and Intel Macs, from macOS 12 on (Info.plist says the same). Newer macOS features are
# used where the Mac has them; Apple's on-device model (Talk's "On This Mac") needs macOS 26 on Apple silicon.
MIN_MACOS=12.0
echo "Compiling for Apple silicon…"
swiftc -O -swift-version 5 -target "arm64-apple-macos$MIN_MACOS" -framework Cocoa Sources/*.swift -o "$BUILD/Void-arm64"
echo "Compiling for Intel…"
swiftc -O -swift-version 5 -target "x86_64-apple-macos$MIN_MACOS" -framework Cocoa Sources/*.swift -o "$BUILD/Void-x86_64"
lipo -create "$BUILD/Void-arm64" "$BUILD/Void-x86_64" -output "$APP/Contents/MacOS/Void"
cp Info.plist "$APP/Contents/Info.plist"
# Translations: Localizations/<language>.lproj/Localizable.strings (see README → Translating Void).
for l in Localizations/*.lproj; do [ -d "$l" ] && cp -R "$l" "$APP/Contents/Resources/"; done

echo "Drawing app icon…"
"$APP/Contents/MacOS/Void" --icon "$BUILD/icon_1024.png"
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$BUILD/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$BUILD/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Signed with "Void Local Signing" when this Mac has it (tools/local-signing.sh): macOS then sees each new build as
# the same Void and keeps the permissions you gave it. Otherwise ad-hoc. package.sh signs the downloads ad-hoc again,
# so they never carry it.
LOCAL_KC="$HOME/Library/Keychains/void-local-signing.keychain-db"
if [ -f "$LOCAL_KC" ] && security unlock-keychain -p "" "$LOCAL_KC" 2>/dev/null \
   && codesign --force --keychain "$LOCAL_KC" --sign "Void Local Signing" "$APP" >/dev/null 2>&1; then
  echo "Signed with Void Local Signing."
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
echo "Built $(pwd)/$APP"
