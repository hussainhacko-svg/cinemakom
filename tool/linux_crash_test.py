#!/usr/bin/env python3
"""The crash reports and the recovery screen on Linux (docs/CRASHES.md §6.10):
the real app is crashed, frozen and killed in every way, and what arrives at a
stand-in on this PC, through our relay's code, is checked.

    fvm flutter build linux --release --dart-define=CRASH_TEST=true \\
        --dart-define=CRASH_REPORTS=http://key@127.0.0.1:8900/1
    tool/linux_crash_test.py [--only NAME] [--shots build/recovery]
    tool/linux_crash_test.py --app <AppImage> --live   # to the build's own address

Nothing shows on this screen and the installed Cinemakom isn't touched: each
part runs in its own invisible Wayland compositor (sway, headless), with its
own D-Bus session, HOME and XDG folders. Needs sway, dbus-run-session, grim,
wtype and Node 22.13+. ~1 min.
"""
import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

sys.dont_write_bytecode = True
import crash_reports_test as android  # noqa: E402

ID = "io.github.sharon_xa.cinemakom"
BUNDLE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..",
                      "build/linux/x64/release/bundle/cinemakom")
FIELDS = android.FIELDS - {"sdk", "threads", "fingerprint"} | {"user"}
TAGS = {"step", "seconds", "ui", "apk", "language", "commit", "desktop", "gpu"}


class Computer:
    """An invisible screen, a home folder and a relay of its own."""

    def __init__(self, name, args, language="en", online=True, reports=True):
        self.name, self.args = name, args
        self.dir = tempfile.mkdtemp(prefix=f"cinemakom-{name}-")
        run = f"{self.dir}/run"
        os.mkdir(run, 0o700)
        with open(f"{self.dir}/sway", "w") as f:
            f.write("output HEADLESS-1 resolution 1280x800\n"
                    "default_border none\n"
                    f"exec sh -c 'echo $WAYLAND_DISPLAY $SWAYSOCK > {self.dir}/display'\n")
        env = {k: v for k, v in os.environ.items()
               if k not in ("WAYLAND_DISPLAY", "DISPLAY", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE",
                            "DBUS_SESSION_BUS_ADDRESS")}
        env.update(XDG_RUNTIME_DIR=run, WLR_BACKENDS="headless", WLR_LIBINPUT_NO_DEVICES="1",
                   XDG_CURRENT_DESKTOP="sway")
        self.sway = subprocess.Popen(["sway", "-c", f"{self.dir}/sway"], env=env,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.wait(lambda: os.path.exists(f"{self.dir}/display")
                  and len(open(f"{self.dir}/display").read().split()) == 2, 10)
        display, sock = open(f"{self.dir}/display").read().split()
        self.env = dict(env, WAYLAND_DISPLAY=display, SWAYSOCK=sock, HOME=f"{self.dir}/SECRET-NAME",
                        CINEMAKOM_CRASH_UNLIMITED="1")
        for kind in ("DATA", "CACHE", "STATE", "CONFIG"):
            self.env[f"XDG_{kind}_HOME"] = f"{self.env['HOME']}/{kind.lower()}"
            os.makedirs(f"{self.env[f'XDG_{kind}_HOME']}/{ID}")
        with open(f"{self.env['XDG_DATA_HOME']}/{ID}/shared_preferences.json", "w") as f:
            json.dump({"language": language} | ({} if reports else {"crashReports": 0}), f)
        self.state = f"{self.env['XDG_STATE_HOME']}/{ID}"
        self.items = []
        self.port = None
        if not args.live:
            self.port = android.relay(android.stand_in(self.items))
            self.online(online)

    def online(self, on):
        # In place of the build's address: every part has its own relay.
        self.env["CINEMAKOM_CRASH_RELAY"] = (
            f"http://key@127.0.0.1:{self.port if on else 9}/1")

    def wait(self, done, seconds):
        end = time.time() + seconds
        while time.time() < end:
            if done():
                return True
            time.sleep(0.1)
        return False

    def start(self, crash="", **env):
        log = open(f"{self.dir}/app.log", "a")
        self.app = subprocess.Popen(
            ["dbus-run-session", self.args.app],
            env=dict(self.env, CINEMAKOM_CRASH=crash, **env), stdout=log, stderr=log,
            start_new_session=True)
        return self.app

    def crash(self, case, seconds=12):
        """A start that goes wrong; its exit code, or None: still running."""
        app = self.start(case)
        try:
            app.wait(seconds)
        except subprocess.TimeoutExpired:
            pass
        code = app.poll()
        self.stop()
        return code

    def stop(self):
        """Closed by the person."""
        try:
            os.killpg(self.app.pid, signal.SIGTERM)
            self.app.wait(5)
        except (ProcessLookupError, subprocess.TimeoutExpired):
            pass

    def records(self):
        folder = f"{self.state}/starts"
        names = sorted(os.listdir(folder), key=lambda n: int(n.split(".")[0])) \
            if os.path.isdir(folder) else []
        return [open(f"{folder}/{n}").read() for n in names]

    def events(self):
        return [json.loads(b) for t, b in list(self.items) if t == "event"]

    def arrives(self, n, seconds=10):
        return self.wait(lambda: len(self.events()) >= n, seconds)

    def press(self, *keys):
        # Each in its own wtype, or the first is missed as its keyboard comes.
        for key in keys:
            subprocess.run(["wtype", "-s", "200", "-k", key, "-s", "200"], env=self.env, check=False)

    def shot(self, name):
        if self.args.shots:
            os.makedirs(self.args.shots, exist_ok=True)
            subprocess.run(["grim", f"{self.args.shots}/{name}.png"], env=self.env, check=False)

    def close(self):
        self.sway.terminate()
        self.sway.wait()
        shutil.rmtree(self.dir, ignore_errors=True)


def exception(event):
    return android.exception(event)[0]


def clean(events):
    """What no report may hold."""
    wrong = []
    for e in events:
        text = json.dumps(e)
        wrong += [f"field {k}" for k in e if k not in FIELDS]
        wrong += [f"tag {k}" for k in e["tags"] if k not in TAGS]
        # `package:cinemakom/features/home/…` is code.
        wrong += [w for w in ("SECRET", '"/', "file:", "/tmp/", os.environ.get("USER", "-"))
                  if w in text.replace("io.github.sharon_xa", "")]
        if os.uname().nodename in text.replace(os.uname().release, ""):
            wrong.append("the computer's name")
        if e.get("user") != {"ip_address": "0.0.0.0"}:
            wrong.append("user")
        if not re.fullmatch(re.escape(ID) + r"\.crashtest@[\d.]+\+\d+", e.get("release") or ""):
            wrong.append(f"release {e.get('release')}")
    return wrong


def kinds(name, args, cases):
    """Each case is a start that ends badly, then a good one, which sends it."""
    c, said = Computer(name, args), []
    try:
        for case, kind, step, ends in cases:
            before = len(c.events())
            code = c.crash(case, 32 if case.endswith("freeze") else 9 if ends else 6)
            c.start()
            arrived = args.live or c.arrives(before + 1)
            time.sleep(2 if args.live else 0.3)
            c.stop()
            if args.live:
                said.append((True, f"{case}: exit {code}"))
                continue
            new = c.events()[before:]
            e = new[0] if new else {"tags": {}}
            frames = (exception(e).get("stacktrace") or {}).get("frames") or []
            native = kind in ("SIGSEGV", "SIGABRT", "AppHang")
            placed = sum("package" in f for f in frames)
            ok = (arrived and len(new) == 1 and exception(e).get("type") == kind
                  and e["tags"].get("step") == step and (code is not None) == ends
                  and frames and (not native or placed >= len(frames) - 3) and not clean(new))
            said.append((ok, f"{case}: exit {code}, {[exception(x).get('type') for x in new]} "
                             f"{e['tags']}, {len(frames)} frames, {placed} in a known library"
                             f" {clean(new) or ''}"))
        normal = c.records()[-1]
        said.append(("step home" in normal and "died" not in normal and "hang" not in normal,
                     "a normal start says nothing went wrong"))
    finally:
        c.close()
    return said


def recovery(name, args, case, language):
    """Two bad starts, the recovery screen, Try again."""
    c, said = Computer(name, args, language), []
    try:
        # A run before them, to have the language on record.
        c.start()
        c.wait(lambda: "step home" in "".join(c.records()), 10)
        time.sleep(1)
        c.stop()
        c.crash(case)
        c.crash(case)
        c.start(case)
        up = c.wait(lambda: "step recovery" in c.records()[-1], 8)
        said.append((up, f"{case} twice: the recovery screen opens"))
        if not args.live:
            # The first crash was sent by the second start only if it got far
            # enough to have Dart.
            c.arrives(1)
            said.append((len(c.events()) >= 1 and not clean(c.events()),
                         f"a report left without a press ({len(c.events())}) {clean(c.events()) or ''}"))
        time.sleep(2)
        c.shot(f"linux-{language}")
        said.append((c.app.poll() is None and "died" not in c.records()[-1],
                     "it stays, though the app would crash again"))
        c.press("Tab", "Return")
        c.wait(lambda: c.app.poll() is not None, 8)
        again = c.records()[-1]
        said.append(("step recovery" not in again and ("died native" in again or "failed" in again),
                     "Try again starts the app itself, which crashes again"))
        c.start()
        said.append((c.wait(lambda: "step recovery" in c.records()[-1], 8),
                     "and the recovery screen comes back"))
        # Now it would start well.
        c.stop()
        c.start()
        c.wait(lambda: "step recovery" in c.records()[-1], 8)
        time.sleep(1.5)
        c.press("Tab", "Return")
        said.append((c.wait(lambda: "step home" in c.records()[-1], 8) and c.app.poll() is None,
                     "Try again, when nothing is wrong any more: the app opens"))
        time.sleep(1)
        c.shot(f"linux-{language}-after")
        c.stop()
    finally:
        c.close()
    return said


def switched_off(name, args):
    """Reports off: nothing leaves, unless a person asks in the recovery."""
    c, said = Computer(name, args, reports=False), []
    try:
        os.makedirs(c.state, exist_ok=True)
        open(f"{c.state}/crash-reports-off", "w").close()
        c.crash("home:signal")
        c.crash("home:signal")
        c.start()
        up = c.wait(lambda: "step recovery" in c.records()[-1], 8)
        time.sleep(3)
        said.append((up and not c.events(), f"off: recovery, {len(c.events())} sent by itself"))
        c.press("Return")
        c.arrives(1, 5)
        time.sleep(1)
        c.shot("linux-sent")
        said.append((len(c.events()) == 1 and not clean(c.events()),
                     f"Send report: {len(c.events())} sent"))
        c.stop()
    finally:
        c.close()
    return said


def stopped(name, args):
    """Stopped for longer than a freeze takes, again and again: not one."""
    c, said = Computer(name, args), []
    try:
        c.start()
        c.wait(lambda: "step home" in "".join(c.records()), 10)
        time.sleep(1)
        for _ in range(3):
            os.killpg(c.app.pid, signal.SIGSTOP)
            time.sleep(9)
            os.killpg(c.app.pid, signal.SIGCONT)
            time.sleep(2.5)
        c.stop()
        c.start()
        time.sleep(3)
        c.stop()
        said.append(("hang" not in "".join(c.records()) and not c.events(),
                     f"stopped 3 times for 9 s: no freeze, {len(c.events())} sent"))
    finally:
        c.close()
    return said


def no_connection(name, args):
    c, said = Computer(name, args, online=False), []
    try:
        c.crash("home:signal")
        c.start()
        time.sleep(3)
        c.stop()
        said.append((not c.events(), "no connection: nothing arrived"))
        c.online(True)
        c.start()
        c.arrives(1)
        time.sleep(1)
        c.stop()
        said.append((len(c.events()) == 1, f"then a connection: {len(c.events())} arrived"))
        c.crash("home:kill")
        c.crash("home:kill")
        c.start()
        time.sleep(3)
        said.append(("step home" in c.records()[-1] and len(c.events()) == 1,
                     "killed twice: no recovery, nothing sent"))
        c.stop()
    finally:
        c.close()
    return said


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--app", default=BUNDLE)
    p.add_argument("--only", action="append", metavar="NAME")
    p.add_argument("--shots", metavar="FOLDER")
    p.add_argument("--live", action="store_true",
                   help="only crash it, sending to the build's own address")
    args = p.parse_args()
    args.app = os.path.abspath(args.app)
    parts = {
        "early": lambda n: kinds(n, args, [
            ("process:signal", "SIGSEGV", "process", True),
            ("engine:signal", "SIGSEGV", "engine", True),
            ("engine:abort", "SIGABRT", "engine", True),
            ("dart:throw", "StateError", "dart", True)]),
        "home": lambda n: kinds(n, args, [
            ("plugins:signal", "SIGSEGV", "plugins", True),
            ("run:throw", "StateError", "run", True),
            ("home:throw", "StateError", "home", False),
            ("home:signal", "SIGSEGV", "home", True)]),
        "freeze": lambda n: kinds(n, args, [("home:freeze", "AppHang", "home", False)]),
    }
    if not args.live:
        parts |= {
            "recovery": lambda n: recovery(n, args, "engine:signal", "en"),
            "recovery-ar": lambda n: recovery(n, args, "dart:throw", "ar"),
            "off": lambda n: switched_off(n, args),
            "stopped": lambda n: stopped(n, args),
            "network": lambda n: no_connection(n, args),
        }
    began, failed = time.time(), 0
    chosen = [n for n in parts if not args.only or n in args.only]
    with ThreadPoolExecutor(4) as pool:
        for name, said in zip(chosen, pool.map(lambda n: parts[n](n), chosen)):
            print(name)
            for ok, what in said:
                failed += not ok
                print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    print(f"{failed} failed, {time.time() - began:.0f} s")
    sys.exit(failed > 0)


if __name__ == "__main__":
    main()
