#!/bin/bash
# make-dmg.sh <path/to/App.app> <volume name> <output.dmg>
# A drag-to-install DMG: the app plus a shortcut to /Applications.
set -euo pipefail
APP="$1"; VOL="$2"; OUT="$3"
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
[ -n "${README:-}" ] && [ -f "$README" ] && cp "$README" "$STAGE/Read Me.md"
mkdir -p "$(dirname "$OUT")"
hdiutil create -quiet -volname "$VOL" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
echo "✓ $OUT"
