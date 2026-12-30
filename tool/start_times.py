#!/usr/bin/env python3
"""How long the start of a release build takes, step by step, until Home
shows content and its first picture (docs/OPTIMIZATION.md Z1).

  tool/start_times.py android [-s <serial>] [-n 14] [--package <id>]
  tool/start_times.py linux [<binary>] [-n 14]

Every start is cold: the app is ended first. The app writes its own times in
its activity log (`start`, start_record.dart), counted from when its process
began; "launch" is what comes before that. The first start is thrown away.
The network is part of `content` and `picture`, so compare two builds in one
sitting, one start of each in turn.

Android: the app must be installed and past its first launch, the screen on
and unlocked. It is stopped and opened; its data isn't touched. If it wasn't
running it's stopped again at the end.

Linux: runs in folders of its own (a temporary HOME and XDG_*), so the
installed app's library isn't touched, on an invisible sway screen of its own
(needs sway). --here opens the windows on this desktop instead: the real
compositor and screen (don't touch the machine meanwhile). The app gets
Wayland and never X11 or Xwayland, either way. The thrown
away first start fills the image cache, so the others start as a user's do.
"""
import argparse
import json
import os
import re
import shutil
import statistics
import subprocess
import tempfile
import time

LINE = re.compile(r" start\s+(.*) \(ms from (\d+)\)")
WAIT = 25


def parse(log, since):
    """The steps and their times, and when the process began. Not an older
    start's, still in the log until the app opens a new one."""
    if not (m := LINE.search(log)) or int(m[2]) < since:
        return None
    steps = {}
    for part in m[1].split(" · "):
        word, ms = part.rsplit(" ", 1)
        steps[word] = int(ms)
    return steps, int(m[2])


def wait_for(read, since):
    end = time.monotonic() + WAIT
    while time.monotonic() < end:
        if found := parse(read(), since):
            return found
        time.sleep(0.4)
    return None


class Android:
    def __init__(self, serial, package):
        self.adb = ["adb"] + (["-s", serial] if serial else [])
        self.package = package
        self.log = f"/sdcard/Android/data/{package}/files/logs/current.log"
        self.activity = self.launcher()
        self.was_running = bool(self.sh(f"pidof {package}").strip())

    def sh(self, cmd):
        return subprocess.run([*self.adb, "shell", cmd], capture_output=True,
                              text=True, timeout=60).stdout

    def start(self):
        self.sh(f"am force-stop {self.package}")
        time.sleep(1.5)
        # The key keeps a screen that's on from going to sleep.
        out = self.sh(f"input keyevent WAKEUP; date +%s%3N; am start -W -n {self.activity}")
        asked = int(out.split()[0])
        found = wait_for(lambda: self.sh(f"cat {self.log} 2>/dev/null"), asked)
        if not found:
            return None
        steps, zero = found
        total = re.search(r"TotalTime: (\d+)", out)
        return {"launch": zero - asked,
                **({"android's": int(total[1])} if total else {}), **steps}

    def launcher(self):
        """What the home screen opens: a TV's is another activity."""
        tv = "leanback" in self.sh("pm list features")
        out = self.sh("cmd package resolve-activity --brief -a android.intent.action.MAIN "
                      f"-c android.intent.category.{'LEANBACK_' if tv else ''}LAUNCHER "
                      f"{self.package}").split()
        if not out or "/" not in out[-1]:
            raise SystemExit(f"{self.package} isn't installed there")
        return out[-1]

    def end(self):
        if not self.was_running:
            self.sh(f"am force-stop {self.package}")


class Linux:
    def __init__(self, binary, here):
        self.binary = os.path.abspath(binary)
        self.home = tempfile.mkdtemp(prefix="cinemakom-start-")
        self.env = {**os.environ, "HOME": self.home}
        # Wayland alone, as the app is supported: never X11 or Xwayland, also
        # where the session offers both (GDK_BACKEND=wayland,x11,*).
        self.env.pop("DISPLAY", None)
        self.env["GDK_BACKEND"] = "wayland"
        self.sway = None if here else self.screen()
        for name in ("DATA", "CACHE", "STATE", "CONFIG"):
            folder = os.path.join(self.home, name.lower())
            os.makedirs(folder, exist_ok=True)
            self.env[f"XDG_{name}_HOME"] = folder
        # The language question answered, as after the first launch.
        settings = os.path.join(self.home, "data",
                                "io.github.sharon_xa.cinemakom",
                                "shared_preferences.json")
        if not os.path.exists(settings):
            os.makedirs(os.path.dirname(settings), exist_ok=True)
            with open(settings, "w") as f:
                json.dump({"language": "en"}, f)

    def screen(self):
        run = os.path.join(self.home, "run")
        os.mkdir(run, 0o700)
        for name in ("WAYLAND_DISPLAY", "SWAYSOCK",
                     "HYPRLAND_INSTANCE_SIGNATURE"):
            self.env.pop(name, None)
        self.env.update(XDG_RUNTIME_DIR=run, ALSA_CONFIG_PATH="/dev/null")
        config = os.path.join(self.home, "sway")
        with open(config, "w") as f:
            f.write("output * resolution 1280x800\nxwayland disable\n")
        sway = subprocess.Popen(
            ["sway", "--unsupported-gpu", "-c", config],
            env={**self.env, "WLR_BACKENDS": "headless",
                 "WLR_LIBINPUT_NO_DEVICES": "1"},
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        end = time.monotonic() + 15
        while time.monotonic() < end and sway.poll() is None:
            if found := [n for n in os.listdir(run)
                         if re.fullmatch(r"wayland-\d+", n)]:
                self.env["WAYLAND_DISPLAY"] = found[0]
                time.sleep(0.5)
                return sway
            time.sleep(0.1)
        sway.kill()
        raise SystemExit("sway didn't start")

    def read(self):
        for root, _, names in os.walk(os.path.join(self.home, "state")):
            if "current.log" in names:
                with open(os.path.join(root, "current.log"), errors="replace") as f:
                    return f.read()
        return ""

    def start(self):
        asked = time.time() * 1000
        app = subprocess.Popen([self.binary], env=self.env,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            found = wait_for(self.read, asked)
        finally:
            app.terminate()
            try:
                app.wait(5)
            except subprocess.TimeoutExpired:
                app.kill()
                app.wait()
        if not found:
            return None
        steps, zero = found
        return {"launch": round(zero - asked), **steps}

    def end(self):
        if self.sway:
            self.sway.terminate()
            self.sway.wait()
        shutil.rmtree(self.home, ignore_errors=True)


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("where", choices=["android", "linux"])
    p.add_argument("binary", nargs="?",
                   default="build/linux/x64/release/bundle/cinemakom")
    p.add_argument("-s", "--serial")
    p.add_argument("-n", type=int, default=14)
    p.add_argument("--package", default="io.github.sharon_xa.cinemakom")
    p.add_argument("--here", action="store_true", help="Linux: on this desktop")
    p.add_argument("--json", help="also write every start here")
    a = p.parse_args()
    device = (Android(a.serial, a.package) if a.where == "android"
              else Linux(a.binary, a.here))
    runs, missed = [], 0
    try:
        for i in range(a.n + 1):
            run = device.start()
            if run is None:
                missed += 1
                print(f"start {i}: no times in the log after {WAIT} s", flush=True)
                if missed == 3:
                    break
            elif i:
                runs.append(run)
                print(f"start {i}: content {run.get('content')}, "
                      f"picture {run.get('picture')}", flush=True)
    finally:
        device.end()
    if not runs:
        raise SystemExit("nothing measured")
    if a.json:
        with open(a.json, "w") as f:
            json.dump(runs, f, indent=1)
    words = sorted({w for r in runs for w in r},
                   key=lambda w: statistics.median([r[w] for r in runs if w in r]))
    words.sort(key=lambda w: w not in ("launch", "android's"))
    print(f"\n{len(runs)} cold starts, ms after the process began")
    print(f"{'median':>7} {'least':>6} {'most':>6}  step")
    for w in words:
        v = [r[w] for r in runs if w in r]
        few = f"  (in {len(v)})" if len(v) < len(runs) else ""
        print(f"{statistics.median(v):7.0f} {min(v):6} {max(v):6}  {w}{few}")


main()
