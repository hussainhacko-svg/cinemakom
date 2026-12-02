#!/usr/bin/env python3
"""How long each video frame stays on screen, from a screen recording
(docs/PLAYER.md §14). Record the screen at the display's rate with a
constant frame rate while a video plays alone, then:

  tool/screen_cadence.py rec.mp4 [threshold]

On the laptop: gpu-screen-recorder -w screen -f 60 -fm cfr -k h264 -q ultra
-o rec.mp4 (stop it with SIGINT). 23.976 fps on a 60 Hz screen should show
each frame for 2 or 3 refreshes; a 4 next to a 1 is a hitch. A still shot
merges frames (5 = 3 + 2), so judge with a clip whose every frame differs,
e.g. ffmpeg's testsrc2 at 3840x2160 and 24000/1001. Needs ffmpeg.
"""
import subprocess, sys, collections
path = sys.argv[1]; W, H = 160, 90
# The middle of the screen (the video), small and grey: enough to tell frames apart.
raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-vf',
    f'crop=iw*0.6:ih*0.6,scale={W}:{H},format=gray', '-f', 'rawvideo', '-'],
    capture_output=True, check=True).stdout
n = len(raw) // (W * H)
frames = [raw[i*W*H:(i+1)*W*H] for i in range(n)]
diffs = [sum(abs(a - b) for a, b in zip(frames[i], frames[i-1])) / (W*H) for i in range(1, n)]
s = sorted(diffs)
print(f'{n} captured frames; diff p10 {s[len(s)//10]:.2f} p50 {s[len(s)//2]:.2f} p90 {s[len(s)*9//10]:.2f}')
thr = float(sys.argv[2]) if len(sys.argv) > 2 else max(0.6, s[len(s)//2] * 0.25)
runs, cur = [], 1
for d in diffs:
    if d > thr: runs.append(cur); cur = 1
    else: cur += 1
runs = runs[1:]  # the first run is cut
c = collections.Counter(runs)
print(f'threshold {thr:.2f}; {len(runs)} video frames seen, {len(runs)/(n/60):.2f}/s')
print('refreshes each frame stayed:', dict(sorted(c.items())))
bad = [(i, r) for i, r in enumerate(runs) if r >= 4 or r == 1]
print('frames held >=4 or 1:', len(bad), 'first ones:', bad[:15])
print('sequence:', ''.join(str(min(r, 9)) for r in runs[:120]))
