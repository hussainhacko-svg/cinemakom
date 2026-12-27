#!/usr/bin/env bash
# Downloads in ranges on iOS (docs/DOWNLOADS.md §13.58): builds
# integration_test/ios_ranges_test.dart and runs it on a simulator of its
# own ("cinemakom-ranges-test", made when it's missing), so the app and data
# on your other simulators and devices aren't touched.
#
#   tool/cdn_stand_in.py &
#   tool/ios_ranges_test.sh [--no-build] [suite] [killed] [speed]
#     suite:  every case against the stand-in (~1.5 min)
#     killed: the app killed at 40%, then started again: right away, and
#             after its transfers ended without it; in the middle of the
#             join; before a range fails; with a resumed download waiting
#             its turn; and through the app's repository (~4 min).
#             KILLS='startrepo,0,continuerepo' runs only that one
#     speed:  the live CDN, 1, 4 and 6 ranges (~1.5 min, up to ~1 GB)
#   With no phase: suite and killed.
set -u
cd "$(dirname "$0")/.."
name=cinemakom-ranges-test
app=io.github.sharonxa.cinemakom
build=true
[ "${1:-}" = --no-build ] && { build=false; shift; }
phases=${*:-suite killed}
sim=$(xcrun simctl list devices available | sed -nE "s/^ *$name \(([0-9A-F-]+)\).*/\1/p" | head -1)
[ -n "$sim" ] || sim=$(xcrun simctl create "$name" "iPhone 17" 2> /dev/null)
xcrun simctl bootstatus "$sim" -b > /dev/null
if $build; then
  fvm flutter build ios --simulator --debug -t integration_test/ios_ranges_test.dart || exit 1
fi
xcrun simctl install "$sim" build/ios/iphonesimulator/Runner.app || exit 1
data=$(xcrun simctl get_app_container "$sim" "$app" data)
log=$(mktemp)
pid_app=
failed=0
launch() { # phase, the line to wait for, seconds
  local pid i
  [ $failed = 0 ] || log=$(mktemp) # a failure's log is kept
  # Flutter prints to the system log, not to the console
  xcrun simctl spawn "$sim" log stream --level info --style compact \
    --predicate 'process == "Runner" AND (eventMessage BEGINSWITH "flutter: " OR subsystem == "BackgroundDownloader")' \
    > "$log" 2>&1 &
  pid=$!
  sleep 1
  mkdir -p "$data/Documents"
  echo "$1" > "$data/Documents/ios_ranges_phase"
  pid_app=$(xcrun simctl launch --terminate-running-process "$sim" "$app" | awk '{ print $2 }')
  for ((i = 0; i < $3 * 2; i++)); do
    grep -qE "$2|Some tests failed" "$log" && break
    sleep 0.5
  done
  kill $pid 2> /dev/null
  grep -oE 'flutter: ([0-9:]+ \+|SPEED|asked for|probe:|KILL ME|node|Expected|  Actual|timed out).*' "$log" | cut -c10-600
  grep -qE "$2" "$log" || { echo "FAILED: $1 (log: $log)"; failed=1; }
}
for phase in $phases; do
  echo "== $phase"
  case $phase in
    suite) launch suite 'All tests passed' 240 ;;
    speed) launch speed 'All tests passed' 150 ;;
    killed)
      # what it does before the kill, seconds away, what it does after
      for run in ${KILLS:-start,0,continue start,20,continue \
        cutjoin,0,continue startdown,0,continuedown \
        startdown,25,continuedown startqueued,0,continuequeued \
        startrepo,0,continuerepo}; do
        IFS=, read -r before away after <<< "$run"
        launch "$before" 'KILL ME' 60
        # SIGKILL: no word to the app. Its transfers go on without it, and
        # iOS starts it in the background when they end
        echo idle > "$data/Documents/ios_ranges_phase"
        kill -9 "$pid_app" || failed=1
        sleep 0.5
        kill -0 "$pid_app" 2> /dev/null && { echo 'FAILED: still alive'; failed=1; }
        echo "killed; started again after $away s"
        sleep "$away"
        launch "$after" 'All tests passed' 100
      done ;;
  esac
done
xcrun simctl terminate "$sim" "$app" 2> /dev/null
[ $failed = 0 ] && { rm -f "$log"; echo PASSED; }
exit $failed
