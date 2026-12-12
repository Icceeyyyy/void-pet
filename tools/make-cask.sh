#!/bin/bash
# Fills homebrew/void-pet.rb.template for a release: tools/make-cask.sh owner/repo
# Run ./package.sh first; upload the two .dmg files to the GitHub release tagged v<version> before publishing the cask.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="${1:-}"
[[ "$REPO" =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9._-]{1,100}$ ]] || { echo "usage: tools/make-cask.sh owner/repo" >&2; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
SUMS=dist/SHA256SUMS.txt
[ -f "$SUMS" ] || { echo "no $SUMS: run ./package.sh first" >&2; exit 1; }
ARM=$(awk -v f="Void-$VERSION-macOS-AppleSilicon.dmg" '$2 == f { print $1 }' "$SUMS")
INTEL=$(awk -v f="Void-$VERSION-macOS-Intel.dmg" '$2 == f { print $1 }' "$SUMS")
[ -n "$ARM" ] && [ -n "$INTEL" ] || { echo "$SUMS has no downloads for version $VERSION" >&2; exit 1; }
OUT="${2:-dist/void-pet.rb}"
sed -e "s|@VERSION@|$VERSION|g" -e "s|@SHA_ARM@|$ARM|g" -e "s|@SHA_INTEL@|$INTEL|g" -e "s|@REPO@|$REPO|g" \
    homebrew/void-pet.rb.template > "$OUT"
echo "Wrote $OUT (Void $VERSION for $REPO)"
