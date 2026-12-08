#!/usr/bin/env python3
"""How long each video frame stays on screen, from a screen recording
(docs/PLAYER.md §14). Record the screen at the display's rate with a
constant frame rate while a video plays alone, then:

  tool/screen_cadence.py rec.mp4 [--rate 60]           # any video
  tool/screen_cadence.py rec.mp4 --numbered [--rate 60] [--fps 25] # tool/cadence_clip.sh's clip

On the laptop: gpu-screen-recorder -w screen -f 60 -fm cfr -k h264 -q ultra
-o rec.mp4 (stop it with SIGINT).

Any video: a frame is told from the next by the picture changing, so a still
shot merges frames (5 = 3 + 2); judge only with a clip whose every frame
differs. --numbered reads each frame's number from the clip's bars, so it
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


def bar_span(row):
    """The longest stretch of the row brighter than black (a few pixels of
    blur allowed): the clip's bars, wherever its window is."""
    best, start, gap, end = (0, 0), None, 0, 0
    for i, v in enumerate(list(row) + [0] * 8):
        if v >= 60:
            if start is None:
                start = i
            gap, end = 0, i + 1
        elif start is not None:
            gap += 1
            if gap > 3:
                if end - start > best[1] - best[0]:
                    best = (start, end)
                start, gap = None, 0
    return best


def decode_row(row, w):
    """The clip frame number in one row of a captured frame, or None."""
    left, right = bar_span(row)
    if right - left < w // 8:
        return None
    bar = (right - left) / 18
    vals = [row[int(left + (b + 0.5) * bar)] for b in range(18)]
    hi, lo = max(vals), min(vals[1:17])
    cut = (hi + lo) / 2 if hi - lo > 25 else lo - 1  # all bits 1: 65535
    if vals[0] < cut or vals[17] < cut:
        return None  # the markers aren't where they should be
    n = 0
    for v in vals[1:17]:
        n = n * 2 + (1 if v > cut else 0)
    return n


def read_numbers(path):
    """Each captured frame's clip frame number (None where unreadable): 18
    bars (tool/cadence_clip.sh), a white marker at each end around 16 bits,
    most significant first, read in three rows (about 45, 50 and 55 % down); two
    must agree, so a row that also crosses other windows doesn't count. The
    two levels are read from each frame, as recorders map grey differently
    (KDE on NVIDIA: 128 and 235 come out darker)."""
    probe = subprocess.run(
        ['ffprobe', '-v', 'error', '-select_streams', 'v', '-show_entries',
         'stream=width,height', '-of', 'csv=p=0', path],
        capture_output=True, check=True, text=True).stdout.strip().split(',')
    w = int(probe[0])
    # Three exact rows of the band 42-58 % down (nearest-neighbour picks them).
    vf = 'crop=iw:ih*0.16:0:ih*0.42,scale=iw:3:flags=neighbor'
    out = []
    for frame in gray(path, vf, w, 3):
        rows = [frame[i * w:(i + 1) * w] for i in range(3)]
        got = [decode_row(r, w) for r in rows]
        votes = collections.Counter(n for n in got if n is not None)
        best = votes.most_common(1)
        out.append(best[0][0] if best and best[0][1] >= 2 else None)
    return out


def report_runs(runs, rate, fps=24000 / 1001):
    c = collections.Counter(runs)
    print(f'{len(runs)} video frames seen, {len(runs) * rate / max(1, sum(runs)):.2f}/s')
    print('refreshes each frame stayed:', dict(sorted(c.items())))
    # A frame should stay rate/fps refreshes: 2 or 3 at 60 Hz, 5 at 120 Hz.
    e = rate / fps
    normal = {round(e)} if abs(e - round(e)) < 0.05 else {int(e), int(e) + 1}
    print(f'expected {sorted(normal)} refreshes a frame')
    hitches = sum(v for k, v in c.items() if k not in normal)
    print(f'hitches (held any other count): {hitches}, {hitches * 60 * rate / max(1, sum(runs)):.1f} a minute')
    print('sequence:', ''.join(str(min(r, 9)) for r in runs[:150]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('recording')
    ap.add_argument('threshold', nargs='?', type=float)
    ap.add_argument('--numbered', action='store_true')
    ap.add_argument('--rate', type=float, default=60.0,
                    help="the recording's frame rate (the display's)")
    ap.add_argument('--fps', type=float, default=24000 / 1001,
                    help="the video's frame rate (tool/cadence_clip.sh's)")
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
        report_runs(runs, a.rate, a.fps)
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
    report_runs(runs[1:], a.rate, a.fps)


if __name__ == '__main__':
    main()
