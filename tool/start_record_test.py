#!/usr/bin/env python3
"""The app ended at every step of its start, and what the next start reads
(docs/CRASHES.md C2).

    fvm flutter build apk --release --target-platform android-x64 \\
        --dart-define=CRASH_TEST=true
    tool/start_record_test.py build/app/outputs/flutter-apk/app-release.apk \\
        -s emulator-5554 -s emulator-5556

Every device runs all the cases, side by side with the others. On an emulator
it also reads the records themselves, as root. On a real device it only has
what the next start says it read (the log), and changes no setting of it. The
app is "Cinemakom Crash Test", a package of its own: its data is wiped, and
`adb uninstall` removes it afterwards. Nothing else is touched.

Each case is one start, and the next case's start reads it, so N cases take
N + 1 starts.
"""
import argparse
import re
import subprocess
import sys
import threading
import time

PKG = "io.github.sharon_xa.cinemakom.crashtest"
ACTIVITY = f"{PKG}/io.github.sharon_xa.cinemakom.MainActivity"
STARTS = f"/data/data/{PKG}/no_backup/starts"
ANDROID = ["process", "providers", "sentry", "ready", "activity", "engine", "plugins"]
DART = ["dart", "platform", "dirs", "settings", "run", "first-frame",
        "database", "downloads", "home"]


class Device:
    # Crashes in a row bring the recovery screen, which tool/recovery_test.py
    # tests.
    recovery = False

    def __init__(self, serial):
        self.serial = serial
        self.out = []
        self.failed = 0
        self.root = False
        self.picked = False
        self.starts = 0

    def adb(self, *args, timeout=90):
        r = subprocess.run(["adb", "-s", self.serial, *args], text=True,
                           capture_output=True, timeout=timeout)
        return (r.stdout + r.stderr).strip()

    def sh(self, command):
        return self.adb("shell", command)

    def newest(self):
        """The newest record: its number and its lines without their times.
        Without root: 0 and none."""
        if not self.root:
            return 0, []
        text = self.sh(f"cd {STARTS} 2>/dev/null && n=$(ls -1 | sort -n | tail -n 1)"
                       " && echo $n && cat $n")
        name, _, rest = text.partition("\n")
        number = name.split(".")[0]
        lines = [re.sub(r"^\d+ ", "", l.rstrip("\r")) for l in rest.split("\n")]
        return (int(number) if number.isdigit() else 0), lines

    def wait(self, done, seconds):
        end = time.time() + seconds
        while time.time() < end:
            if done():
                return True
            time.sleep(0.15)
        return False

    def start(self, crash=""):
        """Starts the app to crash at [crash]; what it read of the last one."""
        self.sh(f"am force-stop {PKG}; setprop debug.cinemakom.crash '{crash}'; "
                f"setprop debug.cinemakom.crash.recovery {int(self.recovery)}")
        self.before, _ = self.newest()
        # `logcat -c` doesn't always clear: only what's after this mark counts.
        self.starts += 1
        self.mark = mark = f"start-record-test {self.starts} {time.time():.0f}"
        said = self.sh(f"log -t cinemakom -p i '{mark}'; am start -n {ACTIVITY}")
        if self.root:
            self.wait(lambda: self.newest()[0] > self.before, 15)
        read = []

        def said_it():
            log = self.sh("logcat -d -s cinemakom:I").partition(mark)[2]
            read.extend(re.findall(r"last start: (.*)", log))
            return read
        # HONOR's cleaner stops an app that has crashed a lot, once, as it
        # starts: nothing of ours had run. A person would press it again.
        # Not on an emulator, where a slow start would be counted twice.
        if not self.root and not self.wait(said_it, 3) and not self.sh(f"pidof {PKG}") \
                and "cinemakom" not in self.sh("logcat -d -s cinemakom:I").partition(mark)[2]:
            self.sh(f"am start -n {ACTIVITY}")
        self.wait(said_it, 10)
        if read:
            return read[0].strip()
        return f"(nothing: am said {said!r}, pid {self.sh(f'pidof {PKG}')!r})"

    def check(self, what, ok, detail):
        self.failed += not ok
        self.out.append(f"  {'ok  ' if ok else 'FAIL'} {what}: {detail}")

    def prepare(self, apk):
        self.root = "production" not in self.adb("root")
        time.sleep(1)
        self.adb("wait-for-device")
        if self.root:
            self.sh("settings put global hide_error_dialogs 1")
        # Only a lock screen without a PIN goes away.
        def unlocked():
            self.sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
            time.sleep(1.5)
            return "isKeyguardShowing=true" not in self.sh("dumpsys window")
        assert self.wait(unlocked, 30), "it's locked"
        self.api = self.sh("getprop ro.build.version.sdk")
        self.tv = "android.software.leanback" in self.sh("pm list features")
        self.out.append(f"{self.serial}, Android API {self.api}"
                        f"{'' if self.root else ', no root'}")
        # Not `pm clear`: OnePlus refuses it.
        self.adb("uninstall", PKG)
        try:
            done = self.adb("install", "-g", apk, timeout=60)
        except subprocess.TimeoutExpired:
            # An emulator that has just started can hang on its first.
            done = self.adb("install", "-r", "-g", apk, timeout=120)
        assert "Success" in done, done
        self.start()
        # The first start asks for the language (English is already picked);
        # Home comes after it. Over it, Android's notice that this is a
        # 32-bit app, on a 64-bit phone: OK.
        def answered():
            dumped = self.sh("uiautomator dump /sdcard/ui.xml")
            node = re.search(r'(?:text|content-desc)="(?:Continue|OK)"[^>]*'
                             r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',
                             screen := self.sh("cat /sdcard/ui.xml; rm -f /sdcard/ui.xml"))
            self.screen = f"{dumped} {re.findall(r'content-desc="([^"]+)"', screen)[:8]}"
            if self.tv and "Choose your language" in screen:
                # The TV's page has English focused, and listens to a remote.
                self.picked = True
                self.sh("input keyevent KEYCODE_DPAD_CENTER")
                time.sleep(2)
                return False
            if not node:
                # Without root: the picker was there and has gone.
                return "step home" in self.newest()[1] or (
                    not self.root and self.picked)
            self.picked = self.picked or "Continue" in screen
            a, b, c, d = map(int, node.groups())
            self.sh(f"input tap {(a + c) // 2} {(b + d) // 2}")
            return self.wait(lambda: "step home" in self.newest()[1],
                             3 if self.root else 0.5)
        if not self.wait(answered, 60):
            shot = f"/tmp/never-home-{self.serial.replace(':', '-')}.png"
            with open(shot, "wb") as f:
                subprocess.run(["adb", "-s", self.serial, "exec-out", "screencap", "-p"],
                               stdout=f, timeout=30)
            raise AssertionError(f"never got to Home: {self.screen}, {shot}")

    def run(self, apk):
        try:
            self.prepare(apk)
            self.cases()
        except Exception as e:  # noqa: BLE001
            self.failed += 1
            self.out.append(f"  FAIL stopped: {type(e).__name__}: {e}")
        finally:
            self.sh(f"am force-stop {PKG}; setprop debug.cinemakom.crash ''; "
                    "setprop debug.cinemakom.crash.recovery ''")

    def cases(self):
        # A normal start, to its end: `healthy` after 30 s.
        self.start()
        if self.root:
            self.wait(lambda: "step healthy" in self.newest()[1], 45)
            steps = [l[5:] for l in self.newest()[1] if l.startswith("step ")]
            self.check("a normal start", steps[-1] == "healthy"
                       and set(steps) == {*ANDROID, *DART, "healthy"},
                       " ".join(steps))
        else:
            time.sleep(38)
        want = "last step healthy"

        for how in ("signal", "throw"):
            for step in ANDROID + DART:
                case = f"{step}:{how}"
                read = self.start(case)
                self.read_back(read, want)
                ended = self.one(case, step, how)
                # Up, never opened and no Java crash: the same as a download's
                # process that ended, so the next start skips it on purpose.
                if case != "ready:signal":
                    want = ended
        self.read_back(self.start(), want)

    def read_back(self, read, want):
        if want is None:  # without root: it only must have gone on
            ok = "last step" in read and "crash" not in read and "failed" not in read
            self.check("read back", ok, repr(read))
        else:
            self.check("read back", read.endswith(want), f"{read!r}, wanted {want!r}")

    def one(self, case, step, how):
        """Waits for the case to happen, checks its record, and returns what
        the next start must read."""
        dies = how == "signal" or step in ANDROID
        if dies:
            # Up to Android 8, the process stays until someone closes "has
            # stopped"; its record is written before that.
            if not self.wait(lambda: not self.sh(f"pidof {PKG}") or any(
                    l.startswith("crash") for l in self.newest()[1]), 15):
                self.check(case, False, "the app is still running")
        elif not self.root:
            time.sleep(4)
            self.check(case, bool(self.sh(f"pidof {PKG}")), "the app is still up")
        elif step in ("dart", "run"):
            self.wait(lambda: any(l.startswith("failed") for l in self.newest()[1]), 10)
        else:
            # It goes on: Home, or the splash that says so.
            self.wait(lambda: "step first-frame" in self.newest()[1]
                      and f"step {step}" in self.newest()[1], 10)
            time.sleep(0.7)
        self.sh(f"am force-stop {PKG}")
        if not self.root:
            if step == "first-frame":
                return None  # a later part may have begun, and says more
            if how == "throw" and step in ANDROID:
                return f"last step {step}, crash java.lang.IllegalStateException main"
            if step in ("dart", "run") and not dies:
                return f"last step {step}, failed StateError"
            return f"last step {step}" if dies else None
        number, lines = self.newest()
        steps = [l[5:] for l in lines if l.startswith("step ")]
        last = steps[-1] if steps else "none"
        # As `Start.lastStep`: told late, it doesn't hide what had begun.
        if last == "first-frame" and steps[-2] != "run":
            last = steps[-2]
        text = "\n".join(lines)
        self.check(case, "SECRET" not in text and number == self.before + 1,
                   f"last step {last}, no message in it")
        if how == "throw" and step in ANDROID:
            self.check(case, "\tat " in text, "has a trace")
            return f"last step {step}, crash java.lang.IllegalStateException main"
        if dies:
            self.check(case, steps[-1] == step, f"ended at {steps[-1]}")
            return f"last step {last}"
        if step in ("dart", "run"):
            self.check(case, "\t#0" in text, "has a trace")
            return f"last step {step}, failed StateError"
        if step in ("platform", "dirs", "settings"):
            self.check(case, f"problem {step} StateError" in lines and "run" in steps,
                       "recorded, and the start went on")
        # Goes on after the error: whatever came last.
        return f"last step {last}"


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("apk")
    p.add_argument("-s", action="append", required=True, metavar="SERIAL")
    p.add_argument("-v", action="store_true", help="every check, not only failures")
    args = p.parse_args()
    began = time.time()
    devices = [Device(s) for s in args.s]
    threads = [threading.Thread(target=d.run, args=(args.apk,)) for d in devices]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    for d in devices:
        print(d.out[0])
        for line in d.out[1:]:
            if args.v or "FAIL" in line or "normal start" in line:
                print(line)
        print(f"  {len(d.out) - 1} checks, {d.failed} failed")
    print(f"{time.time() - began:.0f} s")
    sys.exit(any(d.failed for d in devices))


if __name__ == "__main__":
    main()
