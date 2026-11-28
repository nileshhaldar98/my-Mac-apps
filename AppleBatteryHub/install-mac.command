#!/bin/bash
# Builds Battery Hub for this Mac (signed with your Apple ID), installs it in Applications and opens it.
cd "$(dirname "$0")"
mkdir -p build-logs
rm -f build-logs/mac-install.status
export DEVELOPER_DIR="$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)/Contents/Developer"
echo "== Building Battery Hub for Mac (takes a minute)…"
xcodebuild -project AppleBatteryHub.xcodeproj -scheme BatteryHub-macOS -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "${TMPDIR:-/tmp}/BatteryHubBuild/mac" \
  -allowProvisioningUpdates build > build-logs/mac-install.log 2>&1
STATUS=$?
if [ $STATUS -ne 0 ]; then
  echo "BUILD FAILED – see build-logs/mac-install.log"
  grep -E "error:" build-logs/mac-install.log | head -20
  echo "failed" > build-logs/mac-install.status
  exit 1
fi
APP="${TMPDIR:-/tmp}/BatteryHubBuild/mac/Build/Products/Release/BatteryHub.app"
pkill -x BatteryHub 2>/dev/null
DEST=/Applications
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
rm -rf "$DEST/BatteryHub.app"
cp -R "$APP" "$DEST/"
echo "== Installed to $DEST/BatteryHub.app"
open "$DEST/BatteryHub.app"
sleep 4
if pgrep -x BatteryHub >/dev/null; then echo "== Battery Hub is running."; RUN=running; else
  echo "== Battery Hub quit unexpectedly. Saving crash info…"; RUN=crashed
  ls -t "$HOME/Library/Logs/DiagnosticReports"/BatteryHub* 2>/dev/null | head -1 | xargs -I{} cp {} build-logs/ 2>/dev/null
  log show --last 2m --predicate 'process == "BatteryHub"' --style compact 2>/dev/null | tail -60 > build-logs/mac-runtime.log
fi
echo "installed $DEST $RUN" > build-logs/mac-install.status
echo "== Done. Look for the battery icon in your menu bar. You can close this window."
