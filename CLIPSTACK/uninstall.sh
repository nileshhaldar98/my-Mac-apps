#!/usr/bin/env bash
# Removes CLIPSTACK. Asks before deleting your saved clipboard history.
set -euo pipefail

APP_NAME="CLIPSTACK"
BUNDLE_ID="com.nileshhaldar.clipstack"
DATA_DIR="$HOME/Library/Application Support/ClipStack"

echo "==> Quitting CLIPSTACK"
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  sleep 1
fi
pkill -x "$APP_NAME" >/dev/null 2>&1 || true

echo "==> Removing the app"
for dir in "/Applications" "$HOME/Applications"; do
  if [ -d "$dir/$APP_NAME.app" ]; then
    rm -rf "$dir/$APP_NAME.app" && echo "    Removed $dir/$APP_NAME.app"
  fi
done

if [ -d "$DATA_DIR" ]; then
  echo ""
  read -r -p "Also delete your clipboard history in \"$DATA_DIR\"? [y/N] " answer
  case "$answer" in
    [yY]|[yY][eE][sS])
      rm -rf "$DATA_DIR"
      defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
      echo "    Clipboard history and settings deleted."
      ;;
    *)
      echo "    Kept clipboard history at $DATA_DIR"
      ;;
  esac
fi

echo ""
echo "CLIPSTACK has been uninstalled."
echo "If it still appears in System Settings › General › Login Items, remove it there."
