#!/bin/bash
# Edit Deck for DaVinci Resolve — build the DMG.
#   ./build.sh            build the version in VERSION
#   ./build.sh 0.2.0      set a new version, then build
# Output: dist/Edit Deck for Resolve.dmg  +  releases/Edit Deck for Resolve <version>.dmg
set -euo pipefail
cd "$(dirname "$0")"

if [ "${1:-}" != "" ]; then
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 0.2.0"; exit 1; }
  echo "$1" > VERSION
fi
VERSION=$(tr -d ' \n' < VERSION)
sed -i '' -E "s/^local VERSION = \"[0-9.]+\"/local VERSION = \"$VERSION\"/" "Edit Deck.lua"
echo "▸ Building Edit Deck for Resolve $VERSION"

# syntax check when a Lua compiler is around (GitHub's build installs one)
if command -v luac >/dev/null 2>&1; then luac -p "Edit Deck.lua" && echo "✓ Lua syntax OK"; fi

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/dmg" dist releases
cp "Edit Deck.lua" "Install.command" "Uninstall.command" "$WORK/dmg/"
cp README.md "$WORK/dmg/Read Me.md"
chmod +x "$WORK/dmg/"*.command
hdiutil create -quiet -volname "Edit Deck for Resolve $VERSION" -srcfolder "$WORK/dmg" -ov -format UDZO "dist/Edit Deck for Resolve.dmg"
cp "dist/Edit Deck for Resolve.dmg" "releases/Edit Deck for Resolve $VERSION.dmg"
echo "$VERSION" > dist/VERSION
echo "✓ dist/Edit Deck for Resolve.dmg"
echo "✓ releases/Edit Deck for Resolve $VERSION.dmg"
