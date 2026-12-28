#!/usr/bin/env python3
"""How the TV app really moves: the real app, real remote keys, and the
display's own record of when each frame was shown (docs/TV.md §9).

  uv run --with perfetto python tool/tv_motion.py -s <tv-ip:port> \\
      [--package io.github.sharon_xa.cinemakom.dev] [--start] KEYS [KEYS...]

KEYS is one scenario: `down*10@180` presses Down ten times, 180 ms apart;
`down~2500` holds it for 2.5 s, as the remote does (Android repeats it);
`wait~500` does nothing. Join steps with a comma. The app must be on the
screen the scenario starts from; `--start` opens it first and waits.

For each scenario it records a system trace (perfetto, on the TV) and says:
- how long each frame stayed on screen while things moved, in refreshes (1 is
  60 fps, 2 is 30);
- how long Dart took per frame, and what came before a frame that began late:
  a long frame, or other work on the main thread (downloads, parsing);
- from a key arriving to the next frame shown;
- how long the app's main thread (Dart runs there) and raster thread worked
  for a frame, and how long they waited for a core;
- the processor's clock meanwhile.
The trace stays in --out (default build/tv-motion) for ui.perfetto.dev.
"""
import argparse
import collections
import json
import os
import statistics
import subprocess
import time

ADB = os.environ.get('ADB', os.path.expanduser('~/Android/Sdk/platform-tools/adb'))
CODES = {'up': 103, 'down': 108, 'left': 105, 'right': 106, 'ok': 28, 'back': 158}
REFRESH = 1e9 / 60
CONFIG = '''
buffers { size_kb: 65536 fill_policy: RING_BUFFER }
data_sources { config { name: "linux.ftrace" ftrace_config {
  ftrace_events: "sched/sched_switch" ftrace_events: "sched/sched_waking"
  ftrace_events: "power/cpu_frequency"
  atrace_categories: "gfx" atrace_categories: "input" atrace_categories: "view"
  atrace_apps: "%s" } } }
data_sources { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true record_thread_names: true } } }
data_sources { config { name: "android.surfaceflinger.frametimeline" } }
duration_ms: %d
'''


class Tv:
    def __init__(self, serial):
        self.serial = serial

    def shell(self, cmd, **kw):
        return subprocess.run([ADB, '-s', self.serial, 'shell', cmd], text=True,
                              capture_output=True, **kw).stdout


def steps(scenario):
    """The scenario for Android's `uinput` (a remote of our own, there only
    while it runs), and how long it takes."""
    out = [{'command': 'register', 'name': 'Cinemakom Test Remote', 'vid': 0x18d1,
            'pid': 0x2c42, 'bus': 'usb', 'configuration': [
                {'type': 100, 'data': [1]},
                {'type': 101, 'data': sorted(CODES.values())}]}]
    ms = 0

    def wait(n):
        nonlocal ms
        ms += n
        out.append({'command': 'delay', 'duration': n})

    def key(code, value):
        out.append({'command': 'inject', 'events': [1, code, value, 0, 0, 0]})

    wait(1500)  # Android takes a moment to see a new remote
    for step in scenario.split(','):
        if '*' in step:
            name, rest = step.split('*')
            times, every = (rest.split('@') + ['300'])[:2]
            for _ in range(int(times)):
                key(CODES[name], 1)
                wait(60)
                key(CODES[name], 0)
                wait(int(every) - 60)
        else:
            name, held = step.split('~')
            if name != 'wait':
                key(CODES[name], 1)
            wait(int(held))
            if name != 'wait':
                key(CODES[name], 0)
    wait(800)
    return '\n'.join(json.dumps({'id': 1, **o}) for o in out), ms


def report(path, package):
    from perfetto.trace_processor import TraceProcessor
    tp = TraceProcessor(trace=path)

    def q(sql):
        return list(tp.query(sql))

    upid = q(f"select upid from process where name = '{package}' order by upid desc limit 1")
    if not upid:
        print('  the app is not in the trace')
        return
    upid = upid[0].upid
    main = q(f'select utid from thread where upid = {upid} and is_main_thread = 1')[0].utid
    # The app draws in a SurfaceView, whose frames the display doesn't name:
    # the display's own frames are ours while nothing else moves
    ends = sorted(r.ts + r.dur for r in q(
        "select ts, dur from actual_frame_timeline_slice "
        "where dur > 0 and surface_frame_token is null"))
    gaps = [(b - a) / REFRESH for a, b in zip(ends, ends[1:])]
    # A pause of over 0.2 s: nothing moved
    h = collections.Counter(max(1, round(g)) for g in gaps if g < 12)
    n = sum(h.values()) or 1
    print(f'  shown: {len(ends)} frames; refreshes each stayed: '
          + ' '.join(f'{k}x={v}' for k, v in sorted(h.items()))
          + f'; {100 * h[1] / n:.0f}% at 60 fps')

    def slices(where):
        return q(f"select s.ts, s.dur, s.name from slice s join thread_track k "
                 f"on s.track_id = k.id where k.utid = {main} and {where} order by s.ts")

    frames = slices("s.name = 'Animator::BeginFrame'")
    if frames:
        ms = sorted(r.dur / 1e6 for r in frames)
        print(f'  Dart per frame: median {statistics.median(ms):.1f} ms, '
              f'p90 {ms[int(len(ms) * .9)]:.1f}, longest {ms[-1]:.1f}, '
              f'{sum(m > 16.7 for m in ms)} of {len(ms)} over 16.7')
        top = slices('s.depth = 0')
        inframes = sum(r.dur for r in top if r.name == 'VsyncProcessCallback')
        print(f'  main thread: {inframes / 1e6:.0f} ms in frames, '
              f'{(sum(r.dur for r in top) - inframes) / 1e6:.0f} ms in everything else')
        why = collections.Counter()
        for a, b in zip(frames, frames[1:]):
            if not 1.5 < (b.ts - a.ts) / REFRESH < 12:
                continue
            busy = sum(min(r.ts + r.dur, b.ts) - max(r.ts, a.ts) for r in top
                       if r.ts < b.ts and r.ts + r.dur > a.ts)
            why['a long frame' if a.dur > 14e6 else
                'other work' if busy - a.dur > 8e6 else 'neither'] += 1
        print('  frames that began late, after:', dict(why) or 'none')
    keys = slices("s.name like 'deliverInputEvent%'")
    waits = [min(e for e in ends if e > k.ts) - k.ts for k in keys if ends and ends[-1] > k.ts]
    if waits:
        print(f'  key to the next frame shown: median {statistics.median(waits) / 1e6:.0f} ms, '
              f'longest {max(waits) / 1e6:.0f}')
    threads = q(f'''select utid, tid, name, is_main_thread m from thread
        where upid = {upid} and (is_main_thread = 1 or name like '%raster%' or name like '%.ui%')''')
    for t in threads:
        st = {r.state: r.d / 1e6 for r in q(f'''select state, sum(dur) d
            from thread_state where utid = {t.utid} group by state''')}
        total = sum(st.values()) or 1
        print(f"  {t.name}: ran {st.get('Running', 0):.0f} ms, waited for a core "
              f"{st.get('R', 0) + st.get('R+', 0):.0f} ms, of {total:.0f} ms")
    freq = q('''select value v, sum(dur) d from (select c.value, lead(c.ts) over
        (partition by c.track_id order by c.ts) - c.ts dur from counter c
        join cpu_counter_track t on c.track_id = t.id where t.name = 'cpufreq')
        where dur is not null group by v order by v''')
    total = sum(r.d for r in freq) or 1
    if freq:
        print('  clock: ' + ', '.join(f'{r.v / 1e6:.2f} GHz {100 * r.d / total:.0f}%' for r in freq))
    tp.close()


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('scenario', nargs='+',
                    help='or saved .pftrace files, to report on again')
    ap.add_argument('-s', '--serial', default='')
    ap.add_argument('--package', default='io.github.sharon_xa.cinemakom.dev')
    ap.add_argument('--start', action='store_true')
    ap.add_argument('--out', default='build/tv-motion')
    ap.add_argument('--label', default='run')
    a = ap.parse_args()
    if a.scenario[0].endswith('.pftrace'):
        for path in a.scenario:
            print(f'== {path}')
            report(path, a.package)
        return
    tv = Tv(a.serial)
    os.makedirs(a.out, exist_ok=True)
    if a.start:
        tv.shell(f'am force-stop {a.package}; am start --ez trace-systrace true '
                 f'-n {a.package}/io.github.sharon_xa.cinemakom.TvActivity')
        time.sleep(12)
    for i, scenario in enumerate(a.scenario):
        # Keys go to whatever is in front: never to the TV's own screens
        top = tv.shell('dumpsys activity activities | grep -m1 topResumed')
        if f' {a.package}/' not in top:
            raise SystemExit(f'{a.package} is not in front: {top.strip()}')
        script, ms = steps(scenario)
        cfg = CONFIG % (a.package, ms + 1500)
        trace = f'/data/misc/perfetto-traces/tv-motion-{i}.pftrace'
        p = subprocess.Popen([ADB, '-s', a.serial, 'shell',
                              f'perfetto -c - --txt -o {trace}'],
                             stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                             stderr=subprocess.PIPE, text=True)
        p.stdin.write(cfg)
        p.stdin.close()
        time.sleep(0.8)
        r = tv.shell('uinput -', input=script)
        if r.strip():
            print('  uinput:', r.strip()[:300])
        p.wait(timeout=ms / 1000 + 30)
        local = os.path.join(a.out, f'{a.label}-{i}.pftrace')
        subprocess.run([ADB, '-s', a.serial, 'pull', trace, local], capture_output=True)
        tv.shell(f'rm -f {trace}')
        print(f'== {a.label} {scenario}')
        report(local, a.package)


if __name__ == '__main__':
    main()
