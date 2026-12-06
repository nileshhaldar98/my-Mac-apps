#!/bin/bash
# Builds Sweep.app with the Swift command-line compiler (no Xcode project needed)
# and installs it into /Applications. Run:  bash build.sh
set -euo pipefail
cd "$(dirname "$0")"

echo "▸ Checking tools"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed. A window will open to install Apple's free Command Line Tools."
  echo "When it finishes, run this script again."
  xcode-select --install || true
  exit 1
fi
MACOS=$(sw_vers -productVersion | cut -d. -f1)
if [ "$MACOS" -lt 14 ]; then echo "Sweep needs macOS 14 Sonoma or newer."; exit 1; fi

APP="build/Sweep.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "▸ Compiling (about a minute the first time)"
xcrun swiftc -O -parse-as-library -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  Sweep.swift -o "$APP/Contents/MacOS/Sweep"

echo "▸ Making the icon"
make_icon() {
  xcrun swift make_icon.swift build/icon.png 2>/dev/null || return 1
  local ICONSET=build/AppIcon.iconset; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null || return 1
    local d=$((s*2)); sips -z $d $d build/icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null || return 1
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
}
make_icon || echo "  (icon skipped, the app still works)"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Sweep</string>
  <key>CFBundleDisplayName</key><string>Sweep</string>
  <key>CFBundleIdentifier</key><string>com.nileshhaldar.sweep</string>
  <key>CFBundleExecutable</key><string>Sweep</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
</dict>
</plist>
PLIST

echo "▸ Signing (ad-hoc, for this Mac)"
codesign --force --deep --sign - "$APP"

# BUILD_ONLY=1 (used by GitHub Actions): stop after building build/*.app, don't install or launch
if [ "${BUILD_ONLY:-}" = "1" ]; then echo "Built $APP"; exit 0; fi

echo "▸ Installing"
osascript -e 'quit app "Sweep"' >/dev/null 2>&1 || true
DEST="/Applications"
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
rm -rf "$DEST/Sweep.app"
cp -R "$APP" "$DEST/Sweep.app"
echo "✓ Installed to $DEST/Sweep.app"
open "$DEST/Sweep.app"
