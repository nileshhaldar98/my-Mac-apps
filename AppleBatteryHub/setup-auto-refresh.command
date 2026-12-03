#!/bin/bash
# One-time setup: renews Battery Hub on your iPhone automatically every 5 days.
cd "$(dirname "$0")"
PROJ="$(pwd)"
LABEL=com.nileshhaldar.batteryhub.autorefresh
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents" build-logs
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$PROJ/tools/auto-refresh.sh</string></array>
  <key>StartCalendarInterval</key><array>
    <dict><key>Hour</key><integer>11</integer><key>Minute</key><integer>17</integer></dict>
    <dict><key>Hour</key><integer>20</integer><key>Minute</key><integer>43</integer></dict>
  </array>
  <key>StandardOutPath</key><string>$PROJ/build-logs/auto-refresh-agent.log</string>
  <key>StandardErrorPath</key><string>$PROJ/build-logs/auto-refresh-agent.log</string>
</dict></plist>
PL
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "== Auto-refresh installed (checks at 11:17 and 20:43 daily)." || echo "== Could not install the auto-refresh job."
# Today's install counts as the starting point.
[ -f build-logs/last-iphone-install ] || date +%s > build-logs/last-iphone-install
launchctl print "gui/$(id -u)/$LABEL" 2>/dev/null | grep -E "state|path" | head -3
echo "installed" > build-logs/auto-refresh-setup.status
echo "== Done. You can close this window."
