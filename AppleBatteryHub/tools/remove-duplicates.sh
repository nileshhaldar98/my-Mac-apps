#!/bin/bash
# Unregisters every copy of Battery Hub except /Applications/BatteryHub.app (build folders,
# Xcode DerivedData, the iPhone build that Apple Silicon Macs treat as an iPad app).
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
KEEP=/Applications/BatteryHub.app
rm -rf "$HOME"/Library/Developer/Xcode/DerivedData/AppleBatteryHub-*/Build/Products 2>/dev/null
"$LSREG" -dump 2>/dev/null | grep -E "^path: .*BatteryHub(Widgets)?\.(app|appex)" \
  | sed -E 's/^path: +//; s/ \(0x[0-9a-f]+\)$//' | sort -u | while read -r P; do
    case "$P" in "$KEEP"*) continue ;; esac
    echo "unregister: $P"
    "$LSREG" -u "$P" 2>/dev/null
  done
"$LSREG" -f -R "$KEEP" 2>/dev/null
pluginkit -m -i com.nileshhaldar.batteryhub.widgets 2>/dev/null | head -3
killall chronod NotificationCenter 2>/dev/null
echo "done"
