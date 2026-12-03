#!/bin/bash
# Rebuilds Battery Hub and installs it on this Mac AND on your connected iPhone.
# Also use this to refresh the iPhone app before its 7-day free-account limit.
cd "$(dirname "$0")"
mkdir -p build-logs
STATUS=build-logs/update-all.status
echo "running" > $STATUS
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
# Build outside your folders so Spotlight/LaunchServices never registers extra copies of the app.
BUILD="${TMPDIR:-/tmp}/BatteryHubBuild"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
export DEVELOPER_DIR="$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)/Contents/Developer"

xcrun swift tools/iops-dump.swift > build-logs/iops.txt 2>&1
echo "== Generating project"
xcodegen generate > build-logs/xcodegen.log 2>&1 || { echo "xcodegen failed" > $STATUS; cat build-logs/xcodegen.log; exit 1; }

echo "== Building Mac app…"
xcodebuild -project AppleBatteryHub.xcodeproj -scheme BatteryHub-macOS -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$BUILD/mac" -allowProvisioningUpdates build \
  > build-logs/mac-install.log 2>&1
if [ $? -ne 0 ]; then
  echo "MAC BUILD FAILED"; grep -E "error:" build-logs/mac-install.log | head -20
  echo "mac-build-failed" > $STATUS; exit 1
fi
pkill -x BatteryHub 2>/dev/null; sleep 1
DEST=/Applications; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
rm -rf "$DEST/BatteryHub.app"; cp -R "$BUILD/mac/Build/Products/Release/BatteryHub.app" "$DEST/"
open "$DEST/BatteryHub.app"
sleep 4
MAC=installed; pgrep -x BatteryHub >/dev/null || MAC=crashed
echo "== Removing duplicate copies of Battery Hub (old build folders)…"
for APPCOPY in $(find "$PWD/build" "$BUILD" -name "BatteryHub.app" -type d -prune 2>/dev/null); do
  "$LSREG" -u "$APPCOPY" 2>/dev/null
done
rm -rf "$PWD/build"
find "$BUILD" -path "*Products*" -name "BatteryHub.app" -type d -prune -exec "$LSREG" -u {} \; 2>/dev/null
"$LSREG" -f "$DEST/BatteryHub.app" 2>/dev/null
# Make macOS reload the widgets from the new build (the system restarts these automatically).
killall chronod 2>/dev/null; killall NotificationCenter 2>/dev/null
echo "== Mac app: $MAC"

echo "== Looking for your iPhone…"
xcrun devicectl list devices --json-output /tmp/bh-devices.json > /dev/null 2>&1
read -r CORE_ID UDID NAME <<< "$(/usr/bin/python3 - <<'PY'
import json
try:
    d = json.load(open('/tmp/bh-devices.json'))['result']['devices']
except Exception:
    d = []
for x in d:
    hw = x.get('hardwareProperties', {}); cp = x.get('connectionProperties', {})
    if hw.get('platform') == 'iOS' and cp.get('pairingState') == 'paired' and cp.get('tunnelState') != 'unavailable':
        print(x['identifier'], hw.get('udid', ''), x.get('deviceProperties', {}).get('name', 'iPhone').replace(' ', '_')); break
PY
)"
if [ -z "$CORE_ID" ]; then
  echo "== No iPhone found. Connect it with a cable (or same Wi-Fi), unlock it, and run this again."
  echo "mac=$MAC iphone=not-found" > $STATUS; exit 0
fi
echo "== Building iPhone app for $NAME…"
xcodebuild -project AppleBatteryHub.xcodeproj -scheme BatteryHub-iOS -configuration Debug \
  -destination "id=$UDID" -derivedDataPath "$BUILD/iphone" -allowProvisioningUpdates build \
  > build-logs/iphone-install.log 2>&1
if [ $? -ne 0 ]; then
  echo "IPHONE BUILD FAILED"; grep -E "error:" build-logs/iphone-install.log | head -20
  echo "mac=$MAC iphone=build-failed" > $STATUS; exit 1
fi
echo "== Installing on $NAME…"
xcrun devicectl device install app --device "$CORE_ID" "$BUILD/iphone/Build/Products/Debug-iphoneos/BatteryHub.app" \
  >> build-logs/iphone-install.log 2>&1 && IPHONE=installed || IPHONE=install-failed
[ "$IPHONE" = installed ] && date +%s > build-logs/last-iphone-install
# Not launched from here: an app started over the cable is stopped when the cable is unplugged,
# which would cut the Bluetooth link. Open Battery Hub on the iPhone yourself instead.
xcrun devicectl device process launch --device "$CORE_ID" com.nileshhaldar.batteryhub >> build-logs/iphone-install.log 2>&1 \
  && IPHONE="$IPHONE+started" \
  || echo "== Couldn't start it automatically (phone locked?) – open Battery Hub on your iPhone once."
# The iPhone build must not appear as a second "BatteryHub" (iPad-style) app on this Mac.
find "$BUILD" -name "BatteryHub.app" -type d -prune -exec "$LSREG" -u {} \; 2>/dev/null
killall chronod 2>/dev/null
tools/remove-duplicates.sh > build-logs/remove-duplicates.log 2>&1
echo "mac=$MAC iphone=$IPHONE" > $STATUS
echo "== Mac: $MAC   iPhone: $IPHONE"
echo "== Done. You can close this window."
