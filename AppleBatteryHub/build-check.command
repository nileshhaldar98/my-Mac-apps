#!/bin/bash
# Compile-check for Apple Battery Hub (no signing, no install). Writes logs to build-logs/.
cd "$(dirname "$0")"
mkdir -p build-logs
rm -f build-logs/status
exec > >(tee build-logs/run.log) 2>&1
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.homebrew/bin:$PATH"

XCODE_APP=$(ls -d /Applications/Xcode*.app 2>/dev/null | head -1)
[ -n "$XCODE_APP" ] && export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
echo "== Environment"; sw_vers; echo "DEVELOPER_DIR=$DEVELOPER_DIR"; xcodebuild -version
xcodebuild -showsdks 2>&1 | grep -E "iphonesimulator|macosx|iphoneos"

XG=$(command -v xcodegen)
if [ -z "$XG" ] && command -v brew >/dev/null; then brew install xcodegen; XG=$(command -v xcodegen); fi
if [ -z "$XG" ]; then
  echo "== Downloading XcodeGen release"
  curl -fsSL -o /tmp/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip \
    && rm -rf /tmp/xcodegen && unzip -q -o /tmp/xcodegen.zip -d /tmp/xcodegen && XG=/tmp/xcodegen/xcodegen/bin/xcodegen
fi
echo "== XcodeGen: $XG"; "$XG" --version
"$XG" generate || { echo "XCODEGEN FAILED" > build-logs/status; exit 1; }

echo "== Building macOS"
xcodebuild -project AppleBatteryHub.xcodeproj -scheme BatteryHub-macOS -configuration Debug \
  -destination 'generic/platform=macOS' -derivedDataPath "${TMPDIR:-/tmp}/BatteryHubBuild/check" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" build > build-logs/macos.log 2>&1
MAC=$?
echo "macOS exit: $MAC"

echo "== Building iOS (Simulator)"
xcodebuild -project AppleBatteryHub.xcodeproj -scheme BatteryHub-iOS -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "${TMPDIR:-/tmp}/BatteryHubBuild/check" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" build > build-logs/ios.log 2>&1
IOS=$?
echo "iOS exit: $IOS"

echo "mac=$MAC ios=$IOS" > build-logs/status
echo "== Done. You can close this window."
