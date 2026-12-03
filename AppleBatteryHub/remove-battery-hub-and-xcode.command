#!/bin/bash
# Permanently removes: Battery Hub (Mac app, widgets, data, auto-renew job, iCloud folder, iPhone app),
# Xcode with all its data, and XcodeGen. Keeps: this project's source code and the Command Line Tools.
cd "$(dirname "$0")"
mkdir -p build-logs
exec > >(tee build-logs/remove.log) 2>&1
echo "This permanently deletes Battery Hub, Xcode and their data. Press Return to continue, or close this window to cancel."
read -r _

ID=com.nileshhaldar.batteryhub
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
del() { for p in "$@"; do [ -e "$p" ] || continue; rm -rf "$p" && echo "removed: $p" || echo "COULD NOT remove: $p"; done; }

echo "== 1. Stopping Battery Hub and its auto-renew job"
pkill -x BatteryHub 2>/dev/null
launchctl bootout "gui/$(id -u)/$ID.autorefresh" 2>/dev/null
del "$HOME/Library/LaunchAgents/$ID.autorefresh.plist"

echo "== 2. Removing Battery Hub from the iPhone (needs Xcode, so this runs first)"
XCODE=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
IPHONE_DONE=no
if [ -n "$XCODE" ]; then
  export DEVELOPER_DIR="$XCODE/Contents/Developer"
  xcrun devicectl list devices --json-output /tmp/bh-devices.json > /dev/null 2>&1
  CORE_ID=$(/usr/bin/python3 -c "
import json
try: d=json.load(open('/tmp/bh-devices.json'))['result']['devices']
except Exception: d=[]
for x in d:
    if x.get('hardwareProperties',{}).get('platform')=='iOS' and x.get('connectionProperties',{}).get('tunnelState')!='unavailable':
        print(x['identifier']); break")
  if [ -n "$CORE_ID" ] && xcrun devicectl device uninstall app --device "$CORE_ID" "$ID" > /dev/null 2>&1; then
    echo "removed Battery Hub (and all its data) from the iPhone"; IPHONE_DONE=yes
  fi
  rm -f /tmp/bh-devices.json
fi
[ "$IPHONE_DONE" = yes ] || echo "!! iPhone not reachable – delete it by hand: long-press Battery Hub › Remove App › Delete App."

echo "== 3. Removing the Mac app, widgets and data"
"$LSREG" -u /Applications/BatteryHub.app 2>/dev/null
del /Applications/BatteryHub.app "$HOME/Applications/BatteryHub.app"
for dir in "$HOME/Library/Group Containers" "$HOME/Library/Containers" "$HOME/Library/Preferences" \
           "$HOME/Library/Caches" "$HOME/Library/HTTPStorages" "$HOME/Library/Saved Application State" \
           "$HOME/Library/Application Scripts" "$HOME/Library/WebKit"; do
  for p in "$dir"/*com.nileshhaldar.batteryhub*; do del "$p"; done
done
del "$HOME/Library/Application Support/BatteryHub" \
    "$HOME/Library/Mobile Documents/com~apple~CloudDocs/Battery Hub" \
    "${TMPDIR:-/tmp}/BatteryHubBuild"
tccutil reset BluetoothAlways "$ID.mac" > /dev/null 2>&1
defaults delete "$ID.mac" > /dev/null 2>&1
killall chronod NotificationCenter 2>/dev/null

echo "== 4. Removing XcodeGen"
if command -v brew > /dev/null 2>&1 && brew list xcodegen > /dev/null 2>&1; then brew uninstall xcodegen; fi

echo "== 5. Removing Xcode's data in your account"
pkill -x Xcode 2>/dev/null; pkill -x Simulator 2>/dev/null
xcrun simctl shutdown all > /dev/null 2>&1
del "$HOME/Library/Developer/Xcode" "$HOME/Library/Developer/CoreSimulator" "$HOME/Library/Developer/XCPGDevices" \
    "$HOME/Library/Developer/XCTestDevices" "$HOME/Library/Developer/DeveloperDiskImages" \
    "$HOME/Library/Caches/com.apple.dt.Xcode" "$HOME/Library/Caches/com.apple.dt.xcodebuild" \
    "$HOME/Library/Preferences/com.apple.dt.Xcode.plist" "$HOME/Library/Preferences/com.apple.dt.xcodebuild.plist" \
    "$HOME/Library/Saved Application State/com.apple.dt.Xcode.savedState" \
    "$HOME/Library/HTTPStorages/com.apple.dt.Xcode" \
    "$HOME/Library/MobileDevice/Provisioning Profiles" "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
rmdir "$HOME/Library/Developer" 2>/dev/null

echo "== 6. Removing Xcode itself and the shared simulator files (macOS will ask for your password)"
TARGETS=""
for p in /Applications/Xcode*.app /Library/Developer/CoreSimulator; do [ -e "$p" ] && TARGETS="$TARGETS '$p'"; done
if [ -n "$TARGETS" ]; then
  /usr/bin/osascript -e "do shell script \"rm -rf $TARGETS; xcode-select --reset 2>/dev/null; true\" with administrator privileges" \
    && echo "removed:$TARGETS" || echo "!! Xcode was not removed (password cancelled?). You can drag Xcode from Applications to the Bin."
fi

echo
echo "== Done. Kept: the project source code (this folder) and the Command Line Tools (git, Homebrew need them)."
echo "== You can close this window."
