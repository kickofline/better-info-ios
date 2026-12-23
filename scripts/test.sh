#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:-}
temporary=
cleanup() {
  kill "$server" 2>/dev/null || true
  wait "$server" 2>/dev/null || true
  if [[ -n "$temporary" ]]; then xcrun simctl delete "$temporary"; fi
}
PORT=14173 node mock/server.mjs &
server=$!
trap cleanup EXIT
if [[ -z "$device" ]]; then
  temporary=$(xcrun simctl create "BetterINFO Tests" "iPhone 18 Pro")
  device=$temporary
  xcrun simctl boot "$device"
fi
curl --retry 4 --retry-connrefused -fs http://127.0.0.1:14173/__mock >/dev/null
kill -0 "$server"
xcodebuild test -project BetterINFO.xcodeproj -scheme BetterINFO -configuration Debug \
  -destination "id=$device" -derivedDataPath build/dd-test -parallel-testing-enabled NO
