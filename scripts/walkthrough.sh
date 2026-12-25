#!/bin/bash
# Taps through the whole app on the mock server, five simulators at a time, and saves every screenshot.
# usage: [LONG=1] scripts/walkthrough.sh [light|dark] [output folder] [lane numbers, like "1 3"]
set -euo pipefail
cd "$(dirname "$0")/.."
look=${1:-light}; out=${2:-build/shots/$look}; dd=build/dd-walk; run=${3:-0 1 2 3 4}; [[ -z "${LONG:-}" ]] || run=${3:-0 1}
lanes=(ExtrasWalkthrough/testChangedPage,SignInWalkthrough,DayWalkthrough/testDiningGuest,DayWalkthrough/testDiningBetweenSemesters
  DayWalkthrough/testTodayAndSchedule,DayWalkthrough/testTodayWithoutClasses,DayWalkthrough/testDining,ExtrasWalkthrough/testFinals
  CoursesWalkthrough,HoursWalkthrough/testShift,HoursWalkthrough/testUnconfirmedSave,ExtrasWalkthrough/testGradeAlert
  HoursWalkthrough/testHours,MoreWalkthrough/testRecords,ExtrasWalkthrough/testCountdown
  MoreWalkthrough/testCampus,MoreWalkthrough/testMoneyJobsAndPages,ExtrasWalkthrough/testWithoutWorkStudy)
# Slow: these wait for a class to come around. Run them with LONG=1.
[[ -z "${LONG:-}" ]] || lanes=(ExtrasWalkthrough/testCountdownOpensByItself ExtrasWalkthrough/testCountdownTurnsOver)
xcodebuild build-for-testing -quiet -project BetterINFO.xcodeproj -scheme Walkthrough -destination "generic/platform=iOS Simulator" -derivedDataPath $dd >build/walk-build.log 2>&1 || { grep -E "error:" build/walk-build.log | sort -u | cut -c1-240; exit 1; }
[[ -n "${3:-}${LONG:-}" ]] || rm -rf "$out"
rm -rf build/walk-$look-*; mkdir -p "$out"
jobs=(); pids=(); ids=()
finish() {
  kill ${pids[@]+"${pids[@]}"} 2>/dev/null || true
  # Each one is 300 processes that would otherwise run until the next reboot.
  printf '%s\n' ${ids[@]+"${ids[@]}"} | xargs -n1 -P5 xcrun simctl shutdown 2>/dev/null || true
}
trap finish EXIT
for i in $run; do
  name="BetterINFO Walk $i"; port=$((14191 + i))
  id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next((d["udid"] for v in json.load(sys.stdin)["devices"].values() for d in v if d["name"]==sys.argv[1]),""))' "$name")
  [[ -n "$id" ]] || id=$(xcrun simctl create "$name" "iPhone 18 Pro" 2>/dev/null); ids+=("$id")
  PORT=$port node mock/server.mjs & pids+=($!)
  only=(); IFS=, read -ra suites <<<"${lanes[$i]}"
  for s in "${suites[@]}"; do only+=("-only-testing:BetterINFOUITests/$s"); done
  (
    xcrun simctl bootstatus "$id" -b >/dev/null
    if [[ $(xcrun simctl ui "$id" appearance) != "$look" ]]; then  # apps only pick this up after a restart
      xcrun simctl ui "$id" appearance "$look"; xcrun simctl shutdown "$id"; xcrun simctl bootstatus "$id" -b >/dev/null
    fi
    xcrun simctl uninstall "$id" com.drewdettmer.betterinfo || true
    xcrun simctl keychain "$id" reset  # outlives the app
    xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
    TEST_RUNNER_MOCK=http://127.0.0.1:$port xcodebuild test-without-building -project BetterINFO.xcodeproj -scheme Walkthrough \
      -destination "id=$id" -derivedDataPath $dd -resultBundlePath "build/walk-$look-$i.xcresult" "${only[@]}" >"build/walk-$look-$i.log" 2>&1
  ) & jobs+=($!)
done
status=0
for j in "${jobs[@]}"; do wait "$j" || status=1; done
for i in $run; do
  raw=build/walk-$look-$i-raw
  xcrun xcresulttool export attachments --path "build/walk-$look-$i.xcresult" --output-path $raw >/dev/null
  python3 - $raw "$out" <<'PY'
import json,re,shutil,sys
for test in json.load(open(sys.argv[1]+'/manifest.json')):
  for a in test['attachments']:
    m=re.match(r'(\d\d-[a-z0-9-]+?)_\d+_',a['suggestedHumanReadableName'])
    if m: shutil.copy(f"{sys.argv[1]}/{a['exportedFileName']}", f"{sys.argv[2]}/{m[1]}.png")
PY
  rm -rf $raw
done
grep -hE "error: -\[|Test Case.*(passed|failed)" build/walk-$look-*.log | cut -c1-220 || true
exit $status
