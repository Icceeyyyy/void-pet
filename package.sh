#!/bin/bash
# Makes the downloads for a release in dist/: one disk image per kind of Mac, plus their SHA-256 checksums.
#   Void-<version>-macOS-AppleSilicon.dmg   Macs with an Apple chip (M1 and later)
#   Void-<version>-macOS-Intel.dmg          Macs with an Intel processor
# Each holds only its own chip's code (build.sh's Void.app holds both, for building and testing here).
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
rm -rf dist
mkdir -p dist

for ARCH in arm64 x86_64; do
  if [ "$ARCH" = arm64 ]; then KIND=AppleSilicon; else KIND=Intel; fi
  STAGE="build/release-$KIND"
  rm -rf "$STAGE"
  mkdir -p "$STAGE"
  ditto Void.app "$STAGE/Void.app"
  lipo Void.app/Contents/MacOS/Void -thin "$ARCH" -output "$STAGE/Void.app/Contents/MacOS/Void"
  codesign --force --sign - "$STAGE/Void.app" >/dev/null 2>&1
  cp INSTALL.md "$STAGE/Read Me.md"
  cp LICENSE "$STAGE/LICENSE.txt"
  # Clear what extended attributes can be cleared (quarantine, Finder info). macOS keeps com.apple.macl and
  # com.apple.provenance whatever we do: opaque IDs, no names or paths. Done before the Applications link exists,
  # so nothing outside the stage is touched.
  xattr -cr "$STAGE/Void.app" "$STAGE/Read Me.md" "$STAGE/LICENSE.txt" 2>/dev/null || true
  codesign --verify --strict "$STAGE/Void.app"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "Void" -srcfolder "$STAGE" -ov -format UDZO "dist/Void-$VERSION-macOS-$KIND.dmg" >/dev/null
  echo "Made dist/Void-$VERSION-macOS-$KIND.dmg ($(lipo -archs "$STAGE/Void.app/Contents/MacOS/Void"))"
done

(cd dist && shasum -a 256 *.dmg > SHA256SUMS.txt)
cat dist/SHA256SUMS.txt
