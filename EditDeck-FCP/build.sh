#!/bin/bash
# Edit Deck for Final Cut Pro — build the app and DMG.
#   ./build.sh            build the version in VERSION
#   ./build.sh 0.2.0      set a new version, then build
# Output: dist/Edit Deck for Final Cut.dmg  +  releases/Edit Deck for Final Cut <version>.dmg
set -euo pipefail
cd "$(dirname "$0")"

if [ "${1:-}" != "" ]; then
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 0.2.0"; exit 1; }
  echo "$1" > VERSION
fi
VERSION=$(tr -d ' \n' < VERSION)
sed -i '' -E "s/^VERSION = \"[0-9.]+\"/VERSION = \"$VERSION\"/" editdeck_fcp.py
echo "▸ Building Edit Deck for Final Cut $VERSION"
python3 -m py_compile editdeck_fcp.py && rm -rf __pycache__ && echo "✓ Python syntax OK"

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
APP="$WORK/dmg/Edit Deck for Final Cut.app"
mkdir -p "$WORK/dmg" dist releases

# a tiny AppleScript app that runs the Python script (dialogs are native macOS dialogs)
cat > "$WORK/main.applescript" <<'OSA'
set py to POSIX path of (path to resource "editdeck_fcp.py")
try
  do shell script "/usr/bin/python3 " & quoted form of py
on error errMsg number errNum
  if errNum is not -128 then display dialog "Edit Deck couldn't start:" & return & errMsg buttons {"OK"} with title "Edit Deck"
end try
OSA
osacompile -o "$APP" "$WORK/main.applescript"
cp editdeck_fcp.py "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Edit Deck for Final Cut" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $VERSION" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.editdeck.fcp" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.editdeck.fcp" "$APP/Contents/Info.plist"

# re-sign (ad hoc) after adding the script and editing Info.plist, or macOS may call the app damaged
codesign --force --deep -s - "$APP"
codesign --verify --deep "$APP" && echo "✓ App signature OK"
cp README.md "$WORK/dmg/Read Me.md"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname "Edit Deck for Final Cut $VERSION" -srcfolder "$WORK/dmg" -ov -format UDZO "dist/Edit Deck for Final Cut.dmg"
cp "dist/Edit Deck for Final Cut.dmg" "releases/Edit Deck for Final Cut $VERSION.dmg"
echo "$VERSION" > dist/VERSION
echo "✓ dist/Edit Deck for Final Cut.dmg"
echo "✓ releases/Edit Deck for Final Cut $VERSION.dmg"
