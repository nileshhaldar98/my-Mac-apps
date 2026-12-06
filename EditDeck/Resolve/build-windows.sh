#!/bin/bash
# Edit Deck for Resolve — build the Windows download (zip). Runs on a Mac or Linux.
#   ./build-windows.sh   → dist/Edit Deck for Resolve (Windows).zip  +  releases/…<version>.zip
# The version comes from VERSION (set it with ./build.sh X.Y.Z).
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(tr -d ' \n' < VERSION)
echo "▸ Building Edit Deck for Resolve (Windows) $VERSION"
if command -v luac >/dev/null 2>&1; then luac -p "Edit Deck.lua" && echo "✓ Lua syntax OK"; fi
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
PKG="$WORK/Edit Deck for Resolve $VERSION"
mkdir -p "$PKG" dist releases
cp "Edit Deck.lua" Install.cmd Uninstall.cmd "$PKG/"
cp README.md "$PKG/Read Me.md"
rm -f "dist/Edit Deck for Resolve (Windows).zip"
( cd "$WORK" && zip -qr -X "$OLDPWD/dist/Edit Deck for Resolve (Windows).zip" "Edit Deck for Resolve $VERSION" )
cp "dist/Edit Deck for Resolve (Windows).zip" "releases/Edit Deck for Resolve (Windows) $VERSION.zip"
echo "$VERSION" > dist/VERSION
echo "✓ dist/Edit Deck for Resolve (Windows).zip"
