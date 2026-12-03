#!/bin/bash
# Reinstalls Battery Hub on your iPhone every 5 days, before a free Apple ID's 7-day limit.
# Run by a LaunchAgent twice a day; does nothing until 5 days have passed since the last install.
# Usage: auto-refresh.sh [--force]
cd "$(dirname "$0")/.." || exit 0
mkdir -p build-logs
LOG=build-logs/auto-refresh.log
STAMP=build-logs/last-iphone-install
notify() { /usr/bin/osascript -e "display notification \"$1\" with title \"Battery Hub\"" 2>/dev/null; }

now=$(date +%s); last=$(cat "$STAMP" 2>/dev/null || echo 0)
if [ "$1" != "--force" ] && [ $((now - last)) -lt $((5 * 86400)) ]; then
  echo "$(date '+%F %T') not due yet ($(( (now - last) / 86400 )) days since last install)" >> "$LOG"
  exit 0
fi

exec >> "$LOG" 2>&1
echo "===== $(date '+%F %T') refreshing iPhone app"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export DEVELOPER_DIR="$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)/Contents/Developer"
BUILD="${TMPDIR:-/tmp}/BatteryHubBuild"

xcodegen generate > /dev/null || { echo "xcodegen failed"; exit 1; }

xcrun devicectl list devices --json-output /tmp/bh-devices.json > /dev/null 2>&1
read -r CORE_ID UDID <<< "$(/usr/bin/python3 - <<'PY'
import json
try:
    d = json.load(open('/tmp/bh-devices.json'))['result']['devices']
except Exception:
    d = []
for x in d:
    hw = x.get('hardwareProperties', {}); cp = x.get('connectionProperties', {})
    if hw.get('platform') == 'iOS' and cp.get('pairingState') == 'paired' and cp.get('tunnelState') != 'unavailable':
        print(x['identifier'], hw.get('udid', '')); break
PY
)"
if [ -z "$CORE_ID" ]; then
  echo "iPhone not reachable (needs the same Wi-Fi or a cable, and unlocked). Will retry later."
  # Warn once the app is close to expiring.
  [ $((now - last)) -ge $((6 * 86400)) ] && notify "Battery Hub expires soon – connect your iPhone to this Mac's Wi-Fi."
  exit 0
fi

if ! xcodebuild -project AppleBatteryHub.xcodeproj -scheme BatteryHub-iOS -configuration Debug \
     -destination "id=$UDID" -derivedDataPath "$BUILD/iphone" -allowProvisioningUpdates build > build-logs/auto-refresh-build.log 2>&1; then
  echo "build failed – see build-logs/auto-refresh-build.log"
  notify "Couldn't refresh Battery Hub on iPhone (build failed)."
  exit 1
fi

if xcrun devicectl device install app --device "$CORE_ID" "$BUILD/iphone/Build/Products/Debug-iphoneos/BatteryHub.app"; then
  date +%s > "$STAMP"
  xcrun devicectl device process launch --device "$CORE_ID" com.nileshhaldar.batteryhub || true
  tools/remove-duplicates.sh > /dev/null 2>&1
  echo "installed – good for another 7 days"
  notify "Battery Hub on iPhone renewed for another 7 days."
else
  echo "install failed (iPhone locked?) – will retry later"
fi
