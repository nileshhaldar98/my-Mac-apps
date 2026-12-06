#!/bin/bash
# Edit Deck — build the Windows download (a zip with an Install.cmd). Runs on a Mac or Linux.
#   ./build-windows.sh        → dist/Edit Deck for Windows.zip  +  releases/Edit Deck for Windows <version>.zip
# The version comes from CSXS/manifest.xml (set it with ./build.sh X.Y.Z).
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(sed -nE 's/.*ExtensionBundleVersion="([0-9.]+)".*/\1/p' CSXS/manifest.xml | head -1)
[ -n "$VERSION" ] || { echo "Couldn't read the version from CSXS/manifest.xml"; exit 1; }
echo "▸ Building Edit Deck for Windows $VERSION"

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
PKG="$WORK/Edit Deck $VERSION"
mkdir -p "$PKG/com.editdeck.panel"
cp -R CSXS client host "Deck FX" .debug "$PKG/com.editdeck.panel/"
cp installer/windows/install.ps1 installer/windows/uninstall.ps1 \
   "installer/windows/Install Edit Deck.cmd" "installer/windows/Uninstall Edit Deck.cmd" "$PKG/"
cp INSTALL-Windows.md "$PKG/Read Me.md"
find "$PKG" \( -name .DS_Store -o -name '._*' \) -delete

mkdir -p dist releases
rm -f "dist/Edit Deck for Windows.zip"
( cd "$WORK" && zip -qr -X "$OLDPWD/dist/Edit Deck for Windows.zip" "Edit Deck $VERSION" )
cp "dist/Edit Deck for Windows.zip" "releases/Edit Deck for Windows $VERSION.zip"
LIST=$(unzip -l "dist/Edit Deck for Windows.zip")
case "$LIST" in *com.editdeck.panel/CSXS/manifest.xml*) ;; *) echo "Zip check failed"; exit 1;; esac
echo "$VERSION" > dist/VERSION
echo "✓ dist/Edit Deck for Windows.zip  ($(du -h "dist/Edit Deck for Windows.zip" | cut -f1 | tr -d ' '))"
echo "✓ releases/Edit Deck for Windows $VERSION.zip"
