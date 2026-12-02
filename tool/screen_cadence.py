#!/usr/bin/env python3
"""How long each video frame stays on screen, from a screen recording
(docs/PLAYER.md §14). Record the screen at the display's rate with a
constant frame rate while a video plays alone, then:

  tool/screen_cadence.py rec.mp4 [--rate 60]           # any video
  tool/screen_cadence.py rec.mp4 --numbered [--rate 60] # tool/cadence_clip.sh's clip

On the laptop: gpu-screen-recorder -w screen -f 60 -fm cfr -k h264 -q ultra
-o rec.mp4 (stop it with SIGINT).

Any video: a frame is told from the next by the picture changing, so a still
shot merges frames (5 = 3 + 2); judge only with a clip whose every frame
differs. --numbered reads each frame's number from the clip's 16 bars, so it
also finds skipped and out-of-order frames. 23.976 fps at 60 Hz should show
each frame 2 or 3 refreshes; 4 or 1 is a hitch. Needs ffmpeg.
"""
import argparse
import collections
import subprocess


def gray(path, vf, w, h):
    raw = subprocess.run(
        ['ffmpeg', '-v', 'error', '-i', path, '-vf', f'{vf},format=gray',
         '-f', 'rawvideo', '-'], capture_output=True, check=True).stdout
    return [raw[i:i + w * h] for i in range(0, len(raw) - w * h + 1, w * h)]


def read_numbers(path):
    probe = subprocess.run(
        ['ffprobe', '-v', 'error', '-select_streams', 'v', '-show_entries',
         'stream=width', '-of', 'csv=p=0', path],
        capture_output=True, check=True, text=True).stdout.split()
    w = int(probe[0])
    out = []
    for row in gray(path, 'crop=iw:2:0:ih/2,scale=iw:1', w, 1):
        lit = [i for i, v in enumerate(row) if v > 40]
        if len(lit) < w // 4:
            out.append(None)
            continue
        left, right = lit[0], lit[-1] + 1
        bar = (right - left) / 16
        n = 0
        for b in range(16):
            v = row[int(left + (b + 0.5) * bar)]
            n = n * 2 + (1 if v > 147 else 0)
        out.append(n)
    return out


def report_runs(runs, rate):
    c = collections.Counter(runs)
    print(f'{len(runs)} video frames seen, {len(runs) * rate / max(1, sum(runs)):.2f}/s')
    print('refreshes each frame stayed:', dict(sorted(c.items())))
    hitches = sum(v for k, v in c.items() if k >= 4 or k == 1)
    print(f'hitches (held 1 or >= 4): {hitches}, {hitches * 60 * rate / max(1, sum(runs)):.1f} a minute')
    print('sequence:', ''.join(str(min(r, 9)) for r in runs[:150]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('recording')
    ap.add_argument('threshold', nargs='?', type=float)
    ap.add_argument('--numbered', action='store_true')
    ap.add_argument('--rate', type=float, default=60.0,
                    help="the recording's frame rate (the display's)")
    a = ap.parse_args()
    if a.numbered:
        ns = read_numbers(a.recording)
        known = [n for n in ns if n is not None]
        print(f'{len(ns)} captured frames, {len(ns) - len(known)} unreadable')
        runs, skipped, back, cur, last = [], 0, 0, 0, None
        for n in ns:
            if n is None:
                continue
            if n == last:
                cur += 1
                continue
            if last is not None:
                runs.append(cur)
                if n < last:
                    back += 1
                elif n > last + 1:
                    skipped += n - last - 1
            cur, last = 1, n
        runs = runs[1:]  # the first run is cut
        print(f'frames {known[0] if known else "-"}..{known[-1] if known else "-"}: '
              f'skipped {skipped}, out of order {back}')
        report_runs(runs, a.rate)
        return
    W, H = 160, 90
    frames = gray(a.recording, f'crop=iw*0.6:ih*0.6,scale={W}:{H}', W, H)
    n = len(frames)
    diffs = [sum(abs(x - y) for x, y in zip(frames[i], frames[i - 1])) / (W * H)
             for i in range(1, n)]
    s = sorted(diffs)
    print(f'{n} captured frames; diff p10 {s[len(s)//10]:.2f} '
          f'p50 {s[len(s)//2]:.2f} p90 {s[len(s)*9//10]:.2f}')
    thr = a.threshold if a.threshold is not None else max(0.6, s[len(s)//2] * 0.25)
    runs, cur = [], 1
    for d in diffs:
        if d > thr:
            runs.append(cur)
            cur = 1
        else:
            cur += 1
    print(f'threshold {thr:.2f}')
    report_runs(runs[1:], a.rate)


if __name__ == '__main__':
    main()
