#!/bin/bash
cd "$(dirname "$0")"; mkdir -p build-logs
tools/remove-duplicates.sh | tee build-logs/remove-duplicates.log
echo "== Done. You can close this window."
