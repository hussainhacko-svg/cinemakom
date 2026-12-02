#!/usr/bin/env bash
# A 4K 23.976 fps clip whose every frame shows its own number as 16 bars
# (most significant first; dark grey 0, white 1), with a 440 Hz tone, for
# measuring how video reaches the screen (docs/PLAYER.md §14):
#
#   tool/cadence_clip.sh build/cadence/numbered4k24.mp4 [seconds]
#
# Serve it with tool/serve_video.py, play it (the perf-test AppImage plays
# MEMORY_STREAM from 20:00, so the default is 28 minutes), record the
# screen, and read the recording with tool/screen_cadence.py --numbered.
# About 4 minutes on this PC, 38 MB.
set -euo pipefail
out=${1:?output file}; seconds=${2:-1680}
mkdir -p "$(dirname "$out")"
ffmpeg -v error -y \
  -f lavfi -i "color=c=black:s=16x9:r=24000/1001,format=gray" \
  -f lavfi -i "sine=frequency=440:sample_rate=48000" -t "$seconds" \
  -vf "geq=lum='64+166*mod(floor(N/pow(2\,15-X))\,2)',scale=3840:2160:flags=neighbor,format=yuv420p" \
  -c:v libx264 -preset veryfast -crf 18 -g 48 -profile:v high -level 5.1 \
  -c:a aac -b:a 96k -shortest -movflags +faststart "$out"
echo "$out"
