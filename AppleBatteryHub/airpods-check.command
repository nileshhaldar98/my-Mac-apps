#!/bin/bash
# Records exactly what macOS reports about your AirPods (read-only), so Battery Hub can show charging correctly.
cd "$(dirname "$0")"; mkdir -p build-logs
echo "== Reading Bluetooth info (takes a few seconds)…"
system_profiler SPBluetoothDataType -json > build-logs/bt-profile.json 2>/dev/null
ioreg -r -l -k BatteryPercent > build-logs/ioreg-batterypercent.txt 2>/dev/null
ioreg -r -l -n AppleDeviceManagementHIDEventService > build-logs/ioreg-hid.txt 2>/dev/null
pmset -g accps > build-logs/pmset-accps.txt 2>/dev/null
date > build-logs/airpods-check.done
echo "== Done. You can close this window."
