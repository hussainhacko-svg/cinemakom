#!/usr/bin/env bash
# Plays the cadence clip in a perf-test AppImage and records the screen
# while the video plays alone (docs/PLAYER.md §14). Run it on the machine
# being measured, in its desktop session, with the clip served on
# 127.0.0.1:8765 (tool/serve_video.py <clip>):
#
#   tool/cadence_appimage.sh <test AppImage> <out dir> <name> [refresh Hz]
#   tool/screen_cadence.py <out dir>/<name>.mp4 --numbered --rate <Hz>
#
# The test AppImage: tool/build_appimage.sh -o <dir> --label cadence --
#   -t integration_test/memory_test.dart --dart-define=MEMORY_SCENARIO=perf
#   --dart-define=MEMORY_STREAM=http://127.0.0.1:8765/clip.mp4
#   --dart-define=PERF_ROUNDS=1
# It prints mpv's counters and Flutter's frame times (the "perf #1" line).
# Records with gpu-screen-recorder (-w screen). The app runs unpacked, so
# nothing is installed.
set -uo pipefail
image=$(readlink -f "$1"); out=$(readlink -f "$2"); name=$3; hz=${4:-60}
mkdir -p "$out"; work=$(mktemp -d)
trap 'pkill -x cinemakom; rm -rf "$work"' EXIT
pkill -x cinemakom; sleep 1
(cd "$work" && "$image" --appimage-extract >/dev/null)
"$work/squashfs-root/AppRun" > "$out/$name.log" 2>&1 &
for _ in $(seq 1 120); do sleep 1; grep -q "VideoOutput.Resize" "$out/$name.log" && break; done
sleep 18  # past the start and the controls fading
timeout -s INT 22 gpu-screen-recorder -w screen -f "$hz" -fm cfr -k h264 \
  -q ultra -o "$out/$name.mp4" >/dev/null 2>&1
for _ in $(seq 1 240); do
  sleep 1; grep -qE "^perf #1|Some tests failed" "$out/$name.log" && break
done
grep -aE "^perf #1|VideoOutput: (H|S)/W|two libmpv|Some tests failed" "$out/$name.log"
