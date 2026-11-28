#!/bin/bash
# Generates AppleBatteryHub.xcodeproj and opens it.
# 1. Installs XcodeGen with Homebrew if needed (build tool only).
# 2. Writes Config/Local.xcconfig with your Team ID (auto-detected from your Apple Development certificate).
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then
    echo "Installing XcodeGen with Homebrew…"
    brew install xcodegen
  else
    echo "XcodeGen is required: install Homebrew (https://brew.sh) then run: brew install xcodegen"
    exit 1
  fi
fi

if [ ! -f Config/Local.xcconfig ]; then
  TEAM=""
  CERT=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"(.*)"/\1/' || true)
  if [ -n "$CERT" ]; then
    TEAM=$(security find-certificate -c "$CERT" -p 2>/dev/null \
      | openssl x509 -noout -subject 2>/dev/null \
      | sed -nE 's/.*OU *= *([A-Z0-9]{10}).*/\1/p' || true)
  fi
  echo "Your Team ID is in Xcode › Settings › Accounts (a free Apple ID works)."
  read -r -p "Apple Development Team ID [${TEAM}]: " INPUT || true
  TEAM=${INPUT:-$TEAM}
  if [ -z "$TEAM" ]; then
    echo "A Team ID is needed for App Groups (sharing data with the widgets). Sign in to Xcode with your Apple ID and run again."
    exit 1
  fi
  read -r -p "Bundle ID prefix [com.nileshhaldar]: " PREFIX || true
  PREFIX=${PREFIX:-com.nileshhaldar}
  cat > Config/Local.xcconfig <<EOF
// Personal settings – not committed.
BH_DEVELOPMENT_TEAM = ${TEAM}
BH_BUNDLE_PREFIX = ${PREFIX}
EOF
  echo "Wrote Config/Local.xcconfig"
fi

xcodegen generate
open AppleBatteryHub.xcodeproj
