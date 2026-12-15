#!/bin/bash
# Builds EditMouse.app into build/ and installs it into /Applications.
#   bash build.sh                 build + install (quits a running copy first)
#   BUILD_ONLY=1 bash build.sh    build only (used by GitHub Actions)
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Swift isn't installed. A window will open to install Apple's free Command Line Tools."
  echo "When it finishes, run this script again."
  xcode-select --install || true
  exit 1
fi
MACOS=$(sw_vers -productVersion | cut -d. -f1)
if [ "$MACOS" -lt 14 ]; then echo "EditMouse needs macOS 14 Sonoma or newer."; exit 1; fi

# With only the Command Line Tools, the newest SDK needs SwiftUI macro plugins that
# ship with full Xcode. Fall back to the newest SDK that builds without them.
if [ -z "${SDKROOT:-}" ] && [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk; do
    if [ -d "$sdk" ]; then export SDKROOT="$sdk"; break; fi
  done
fi

VERSION=$(tr -d ' \n' < VERSION)

echo "▸ Checking matcher and settings logic"
swift run -c release EditMouseChecks

echo "▸ Compiling EditMouse $VERSION"
swift build -c release --product EditMouse
BIN="$(swift build -c release --product EditMouse --show-bin-path)/EditMouse"

APP="build/EditMouse.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/EditMouse"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"

echo "▸ Making the icon"
make_icon() {
  swift make_icon.swift build/icon.png 2>/dev/null || return 1
  local ICONSET=build/AppIcon.iconset; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null || return 1
    local d=$((s*2)); sips -z $d $d build/icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null || return 1
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
}
make_icon || echo "  (icon skipped, the app still works)"
codesign --force --sign - --identifier app.editmouse.EditMouse "$APP"
echo "✓ Built $APP"

if [ "${BUILD_ONLY:-0}" = "1" ]; then exit 0; fi

echo "▸ Installing into /Applications"
pkill -x EditMouse 2>/dev/null && sleep 1 || true
rm -rf /Applications/EditMouse.app
cp -R "$APP" /Applications/
open /Applications/EditMouse.app
echo "✓ Installed /Applications/EditMouse.app"
echo "  If mappings don't fire after an update: System Settings › Privacy & Security › Accessibility,"
echo "  remove EditMouse with – and add it again (macOS ties the permission to each build)."
