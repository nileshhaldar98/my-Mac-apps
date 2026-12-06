#!/usr/bin/env bash
# Builds CLIPSTACK.app with only the Apple Command Line Tools (no Xcode project needed),
# installs it into /Applications (or ~/Applications) and launches it.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="CLIPSTACK"
BUNDLE_ID="com.nileshhaldar.clipstack"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
MIN_MACOS="14.0"

echo "==> Checking for Apple Command Line Tools"
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1; then
  echo ""
  echo "ERROR: Apple Command Line Tools were not found."
  echo "Install them by running:"
  echo ""
  echo "    xcode-select --install"
  echo ""
  echo "then run 'bash build.sh' again."
  exit 1
fi

ARCH="$(uname -m)"            # arm64 on Apple silicon (M1)
TARGET="${ARCH}-apple-macos${MIN_MACOS}"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
SDK_ARGS=()
if [ -n "$SDK_PATH" ]; then
  SDK_ARGS=(-sdk "$SDK_PATH")
fi

echo "    swiftc: $(command -v swiftc)"
swiftc --version 2>/dev/null | head -n 1 || true

echo "==> Preparing app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Compiling Swift sources (target $TARGET)"
swiftc -O -swift-version 5 \
  -target "$TARGET" \
  ${SDK_ARGS[@]+"${SDK_ARGS[@]}"} \
  Sources/*.swift \
  -lsqlite3 \
  -o "$APP/Contents/MacOS/$APP_NAME"

echo "==> Building app icon"
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
if swiftc -O -swift-version 5 -target "$TARGET" ${SDK_ARGS[@]+"${SDK_ARGS[@]}"} \
      Resources/MakeIcon.swift -o "$BUILD_DIR/MakeIcon" >"$BUILD_DIR/icon.log" 2>&1 \
   && "$BUILD_DIR/MakeIcon" "$ICONSET" >>"$BUILD_DIR/icon.log" 2>&1 \
   && iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" >>"$BUILD_DIR/icon.log" 2>&1; then
  echo "    Icon created."
else
  echo "    WARNING: icon generation failed (see $BUILD_DIR/icon.log). Continuing without a custom icon."
fi

echo "==> Writing Info.plist"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> Signing (ad-hoc)"
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP"

# BUILD_ONLY=1 (used by GitHub Actions): stop after building build/*.app, don't install or launch
if [ "${BUILD_ONLY:-}" = "1" ]; then echo "Built $APP"; exit 0; fi

echo "==> Quitting any running copy"
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  sleep 1
fi
pkill -x "$APP_NAME" >/dev/null 2>&1 || true

echo "==> Installing"
DEST_DIR="/Applications"
if [ ! -w "$DEST_DIR" ]; then
  DEST_DIR="$HOME/Applications"
  mkdir -p "$DEST_DIR"
fi
if ! rm -rf "$DEST_DIR/$APP_NAME.app" 2>/dev/null; then
  echo "    Could not replace $DEST_DIR/$APP_NAME.app, using ~/Applications instead."
  DEST_DIR="$HOME/Applications"
  mkdir -p "$DEST_DIR"
  rm -rf "$DEST_DIR/$APP_NAME.app"
fi
ditto "$APP" "$DEST_DIR/$APP_NAME.app"
xattr -cr "$DEST_DIR/$APP_NAME.app" 2>/dev/null || true

echo "==> Launching"
open "$DEST_DIR/$APP_NAME.app"

cat <<MSG

------------------------------------------------------------
  CLIPSTACK was built and installed successfully.

  Location: $DEST_DIR/$APP_NAME.app

  • Look for the clipboard icon in the menu bar (top right).
  • Clipboard monitoring is already running. Copy anything with ⌘C.
  • Press ⌘⇧V anywhere to open your clipboard history.
  • Closing the window keeps CLIPSTACK running in the background.
    Use the menu bar icon › Quit CLIPSTACK to stop it.

  Launch at Login:
    Menu bar icon › Settings… › General › turn on "Launch at Login".
    If macOS asks, allow it in System Settings › General › Login Items.

  If macOS shows a "Paste from Other Apps" / clipboard prompt,
  choose Allow so CLIPSTACK can save what you copy.
------------------------------------------------------------
MSG
