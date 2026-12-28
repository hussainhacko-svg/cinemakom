#!/usr/bin/env bash
# Builds and runs the native tests that need no display: the video layer's
# frame scheduler (third_party/media_kit_video/linux/frame_schedule.h,
# docs/PLAYER_PERF.md V2) against simulated displays and videos, and the
# start record (linux/runner/start_record.h, docs/CRASHES.md §6.10). CI runs
# it on Linux.
#
#   tool/test_native.sh
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
src=third_party/media_kit_video/linux/test/frame_schedule_test.cc
${CXX:-c++} -std=c++17 -O2 -Wall -Wextra -Werror -o "$out/frame_schedule_test" "$src"
"$out/frame_schedule_test"
src=linux/runner/test/start_record_test.cc
${CXX:-c++} -std=c++17 -O2 -Wall -Wextra -Werror -o "$out/start_record_test" "$src"
"$out/start_record_test"
