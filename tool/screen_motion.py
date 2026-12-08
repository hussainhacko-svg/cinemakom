#!/usr/bin/env python3
"""How a list moved on screen, refresh by refresh, from a screen recording
(docs/DESKTOP.md §8.11): for each recorded frame, whether the cropped area
changed and how many pixels it moved up or down (phase correlation).

  tool/screen_motion.py rec.mp4 X Y W H [--rate Hz] [-v]

Record at the display's rate with a constant frame rate while the wheel
scrolls (gpu-screen-recorder -w screen -f 60 -fm cfr -k h264 -q ultra -o
rec.mp4), and crop a strip that scrolls (posters, not the top bar). Reading
the output: a steady glide is a run of similar numbers; a `.` between two
moves at 60 Hz is a frame that stood still, and a number twice its
neighbours after it is the lurch that makes up for it. On this PC's 200 Hz
screen the recorder keeps every second refresh, so the app's 60 fps reads
as a move every 2 or 3 frames. Needs ffmpeg and numpy.
"""
import re
import subprocess
import sys

import numpy as np


def main():
    path = sys.argv[1]
    x, y, w, h = (int(v) for v in sys.argv[2:6])
    rate = float(sys.argv[sys.argv.index('--rate') + 1]) \
        if '--rate' in sys.argv else 60
    raw = subprocess.run(
        ['ffmpeg', '-v', 'error', '-i', path, '-vf',
         f'crop={w}:{h}:{x}:{y},format=gray', '-f', 'rawvideo', '-'],
        capture_output=True, check=True).stdout
    f = np.frombuffer(raw, np.uint8).reshape(-1, h, w).astype(np.float32)
    win = np.outer(np.hanning(h), np.hanning(w)).astype(np.float32)

    def shift(a, b):
        A = np.fft.rfft2((a - a.mean()) * win)
        B = np.fft.rfft2((b - b.mean()) * win)
        r = A * np.conj(B)
        r /= np.abs(r) + 1e-6
        col = np.fft.irfft2(r, s=a.shape)[:, 0]  # vertical motion only
        i = int(np.argmax(col))
        return -(i if i < h // 2 else i - h)

    out = []
    for i in range(1, len(f)):
        diff = float(np.abs(f[i] - f[i - 1]).mean())
        out.append((i, diff, shift(f[i], f[i - 1]) if diff > 0.8 else 0))
    moving = [o for o in out if o[1] > 0.8]
    print(f'{len(f)} frames at {rate:g} Hz; frames that changed: '
          f'{len(moving)}')
    if '-v' in sys.argv:
        for i, diff, dy in out:
            print(i, f'{diff:6.2f}', dy)
        return
    line = ' '.join(str(dy) if diff > 0.8 else '.' for _, diff, dy in out)
    # Long still stretches (between scrolls) as one mark.
    print(re.sub(r'( \.){15,}', ' [still]', ' ' + line).strip())


if __name__ == '__main__':
    main()
