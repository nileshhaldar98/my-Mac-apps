#!/bin/bash
# Edit Deck — build the installer and DMG.
#
#   ./build.sh                 build the version in CSXS/manifest.xml
#   ./build.sh 1.6.0           set a new version everywhere, then build
#
# Output:
#   dist/Edit Deck Installer.pkg
#   dist/Edit Deck.dmg
#   releases/Edit Deck <version>.dmg      (local copy of every version, kept on this Mac)
#
# Works on any Mac with Xcode Command Line Tools (pkgbuild, productbuild, hdiutil),
# and on GitHub Actions macOS runners.
set -euo pipefail
cd "$(dirname "$0")"

MANIFEST="CSXS/manifest.xml"

if [ "${1:-}" != "" ]; then
  NEW="$1"
  [[ "$NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 1.6.0"; exit 1; }
  # only touch the two version attributes, never the <?xml version="1.0"?> line
  sed -i '' -E "s/ExtensionBundleVersion=\"[0-9.]+\"/ExtensionBundleVersion=\"$NEW\"/; s/(Extension Id=\"com.editdeck.panel.[a-z]+\" Version=)\"[0-9.]+\"/\1\"$NEW\"/" "$MANIFEST"
fi

VERSION=$(sed -nE 's/.*ExtensionBundleVersion="([0-9.]+)".*/\1/p' "$MANIFEST" | head -1)
[ -n "$VERSION" ] || { echo "Couldn't read the version from $MANIFEST"; exit 1; }
echo "▸ Building Edit Deck $VERSION"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ROOT="$WORK/root/com.editdeck.panel"
mkdir -p "$ROOT"

# 1. the panel itself
cp -R CSXS client host "Deck FX" .debug "$ROOT/"
find "$WORK/root" -name .DS_Store -delete

# 2. component package (installs into /Library/Application Support/Adobe/CEP/extensions)
pkgbuild --quiet --root "$WORK/root" --scripts installer/scripts \
  --identifier com.editdeck.panel --version "$VERSION" \
  --install-location "/Library/Application Support/Adobe/CEP/extensions" \
  "$WORK/EditDeckComponent.pkg"

# 3. installer with welcome / finish pages
sed "s/__VERSION__/$VERSION/" installer/distribution.xml > "$WORK/distribution.xml"
mkdir -p dist
productbuild --quiet --distribution "$WORK/distribution.xml" --resources installer/resources \
  --package-path "$WORK" "dist/Edit Deck Installer.pkg"

# 4. DMG
mkdir -p "$WORK/dmg"
cp "dist/Edit Deck Installer.pkg" "$WORK/dmg/"
[ -f INSTALL.md ] && cp INSTALL.md "$WORK/dmg/Read Me.md"
cp "installer/Uninstall Edit Deck.command" "$WORK/dmg/" && chmod +x "$WORK/dmg/Uninstall Edit Deck.command"
hdiutil create -quiet -volname "Edit Deck $VERSION" -srcfolder "$WORK/dmg" -ov -format UDZO "dist/Edit Deck.dmg"

# 5. keep a copy of every version
mkdir -p releases
cp "dist/Edit Deck.dmg" "releases/Edit Deck $VERSION.dmg"

# 6. sanity check: the package really contains this build
pkgutil --expand-full "dist/Edit Deck Installer.pkg" "$WORK/check" >/dev/null
grep -q "ExtensionBundleVersion=\"$VERSION\"" "$(find "$WORK/check" -name manifest.xml | head -1)" || { echo "Version check failed"; exit 1; }

echo "✓ dist/Edit Deck.dmg  ($(du -h "dist/Edit Deck.dmg" | cut -f1 | tr -d ' '))"
echo "✓ releases/Edit Deck $VERSION.dmg"
echo "$VERSION" > dist/VERSION
