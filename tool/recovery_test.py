#!/usr/bin/env python3
"""The recovery screen on Android, after two bad starts (docs/CRASHES.md C5).

    tool/recovery_test.py -s emulator-5554=<x86_64 APK> --shots build/recovery

With the same APK as tool/crash_reports_test.py, on emulators (as root) and
real devices, side by side. It's reinstalled first, and its own data is all it
touches; the text size and rotation it changes go back.
"""
import argparse
import os
import re
import subprocess
import sys
import threading
import time

sys.dont_write_bytecode = True  # no tool/__pycache__
from crash_reports_test import Reports, exception  # noqa: E402
from start_record_test import PKG  # noqa: E402

DATA = f"/data/data/{PKG}/no_backup"


class Recovery(Reports):
    recovery = True

    def __init__(self, serial, shots):
        super().__init__(serial, None, None)
        self.shots = shots

    def ui(self):
        self.sh("uiautomator dump /sdcard/ui.xml")
        return self.sh("cat /sdcard/ui.xml; rm -f /sdcard/ui.xml")

    def words(self):
        return [w for w in re.findall(r'text="([^"]+)"', self.ui())]

    def shown(self, seconds=8):
        """Whether this start shows the recovery screen, by the log: quick,
        and without its texts, so in any language."""
        came = self.wait(lambda: "recovery screen" in self.log(), seconds)
        # Android 7's "keeps stopping" can come late, over the screen.
        time.sleep(1)
        self.close_notice()
        return came

    def log(self):
        return self.sh("logcat -d -s cinemakom:I").partition(self.mark)[2]

    def shot(self, name):
        if self.shots:
            os.makedirs(self.shots, exist_ok=True)
            with open(f"{self.shots}/{self.api}-{name}.png", "wb") as f:
                subprocess.run(["adb", "-s", self.serial, "exec-out", "screencap", "-p"],
                               stdout=f, timeout=30)

    def twice(self, case, dies=True):
        """Two starts that go wrong as [case]; whether the next recovers."""
        for _ in range(2):
            self.crash(case, dies)
            self.close_notice()
        self.start()
        return self.shown()

    def press(self, label, seconds=20, scroll=False):
        """On a TV with the remote: a first tap there only moves the focus."""
        if not self.tv:
            return super().press(label, seconds, scroll)
        end = time.time() + seconds
        while time.time() < end:
            focused = re.search(r'text="([^"]*)"[^>]*focused="true"', self.ui())
            if focused and focused[1].startswith(label):
                self.sh("input keyevent KEYCODE_DPAD_CENTER")
                return True
            if self.shown(1):
                self.sh("input keyevent KEYCODE_DPAD_DOWN")
        return False

    def good(self):
        """As if the last start had been fine, so the next case begins anew."""
        self.sh(f"am force-stop {PKG}")
        if self.root:
            self.sh(f"rm -f {DATA}/starts/*")
        else:
            self.sh("setprop debug.cinemakom.crash ''")
            self.prepare(self.apk)
            self.online()

    def said(self, words, seconds=25):
        return self.wait(lambda: any(w.startswith(words) for w in self.words()), seconds)

    def run(self, apk):
        self.apk = apk
        super().run(apk)

    def cases(self):
        # Crashes before Flutter: its report leaves by itself.
        self.good()
        seen = len(self.events())
        came = self.twice("plugins:throw")
        words = self.words()
        self.shot("en")
        self.check("two crashes, then recovery", came and "Send report" in words
                   and "Try again" in words, f"{words}")
        self.wait(lambda: len(self.events()) >= seen + 2, 15)
        kinds = [exception(e)[0].get("type") for e in self.events()[seen:]]
        self.check("the reports left without a tap",
                   kinds == ["IllegalStateException"] * 2, f"{kinds}")
        # After a touch the first press of a remote only shows the focus.
        self.sh("input keyevent KEYCODE_DPAD_UP; input keyevent KEYCODE_DPAD_UP")
        focused = re.search(r'text="([^"]*)"[^>]*focused="true"', self.ui())
        self.sh("input keyevent KEYCODE_DPAD_CENTER")
        sent = self.said("Sent")
        self.check("Send report, with a remote", sent, f"{focused and focused[1]!r} "
                   f"was focused; now {self.words()}")

        self.sh("input keyevent KEYCODE_BACK")
        time.sleep(1.5)
        # A TCL TV keeps a second, old `mCurrentFocus`.
        left = PKG not in self.sh(
            "dumpsys activity activities | grep topResumedActivity" if self.tv
            else "dumpsys window | grep mCurrentFocus")
        self.start()
        self.check("Back leaves, and it's there next time", left and self.shown(), f"left {left}")

        # Try again, still broken: straight back. Then it works.
        self.sh("setprop debug.cinemakom.crash plugins:throw")
        self.start("plugins:throw")
        back = self.shown() and self.press("Try again")
        died = self.wait(lambda: not self.alive() or "FATAL" in self.sh(
            "logcat -d -s AndroidRuntime:E cinemakom:I").partition(self.mark)[2], 15)
        self.close_notice()
        self.start()
        again = self.shown()
        self.check("Try again while it's broken", back and died and again,
                   f"pressed {back}, crashed {died}, recovery again {again}")
        self.press("Try again")
        home = self.wait(lambda: "step home" in self.newest()[1], 20) if self.root \
            else self.wait(lambda: "Settings" in self.ui(), 25)
        self.check("Try again once it works", home, "Home came in the same process")
        # 30 s of running well is what ends it.
        time.sleep(38)
        self.crash("plugins:throw")
        self.close_notice()
        self.start()
        self.check("30 s of running well begins anew", not self.shown(3), "one crash after it")
        self.good()

        came = self.twice("home:signal")
        self.check("two native crashes", came, "")
        self.good()
        came = self.twice("dart:throw", dies=False)
        self.check("main() failed twice", came, "")
        self.good()
        if int(self.api) >= 30:
            self.crash("home:freeze")
            self.crash("home:signal")
            self.start()
            self.check("an ANR, then a native crash", self.shown(), "")
            self.good()
        if self.root:
            came = self.twice("home:kill")
            self.check("killed twice: no recovery", not came, "nobody knows why")
            self.good()
            self.reports_off()
            self.looks()

    def reports_off(self):
        """Send report works with automatic reports off, because it's asked."""
        # By hand: the setting itself puts back a file that disagrees with it.
        off = self.switch("On", "Off")
        seen = len(self.events())
        self.online(False)
        came = self.twice("home:signal")
        # Below Android 11 only Sentry could tell, and it's off.
        if not came and int(self.api) < 30:
            came = self.twice("plugins:throw")
        self.press("Send report")
        offline = self.said("No connection", 30)
        kept = len(self.events()) - seen
        self.online()
        self.press("Send report")
        sent = self.said("Sent", 40)
        time.sleep(3)
        kinds = [(exception(e)[0].get("type"), len((exception(e)[0].get("stacktrace") or {})
                 .get("frames") or [])) for e in self.events()[seen:]]
        self.check("reports off: only the one asked for", off and came and offline and not kept
                   and sent and len(kinds) == 1,
                   f"switched {off}, recovery {came}, no connection said {offline}, sent {sent}: {kinds}")
        self.good()
        self.switch("Off", "On")
        self.good()

    def looks(self):
        """Arabic, twice the text size, sideways: for a person to look at."""
        came = self.twice("plugins:throw")
        self.sh(f"echo ar > {DATA}/app-language; chmod 666 {DATA}/app-language")
        self.start()
        self.shown()
        time.sleep(1)
        self.shot("ar")
        arabic = "إرسال تقرير" in self.words()
        self.sh("settings put system font_scale 2.0")
        self.start()
        self.shown()
        time.sleep(1)
        self.shot("ar-2x")
        self.sh("settings put system accelerometer_rotation 0; settings put system user_rotation 1")
        time.sleep(2)
        self.shot("ar-2x-landscape")
        # The remote reaches both buttons though they don't fit.
        focused, reached = None, []
        for _ in range(10):
            self.sh("input keyevent KEYCODE_DPAD_DOWN")
            time.sleep(0.4)
            focused = re.search(r'text="([^"]*)"[^>]*focused="true"', self.ui())
            if focused and focused[1] not in reached:
                reached.append(focused[1])
            if len(reached) == 2:
                break
        self.shot("ar-2x-landscape-down")
        self.sh("settings put system user_rotation 0; settings put system font_scale 1.0; "
                f"echo en > {DATA}/app-language")
        self.check("Arabic, 2x text, sideways", came and arabic and focused
                   and focused[1] == "المحاولة مجددًا",
                   f"Arabic {arabic}; Down reached {reached}")


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("-s", action="append", required=True, metavar="SERIAL=APK")
    p.add_argument("--shots", help="a folder for screenshots")
    args = p.parse_args()
    began = time.time()
    devices, threads = [], []
    for pair in args.s:
        serial, apk = pair.split("=", 1)
        devices.append(Recovery(serial, args.shots))
        threads.append(threading.Thread(target=devices[-1].run, args=(apk,)))
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    for d in devices:
        # Without root each case installs it again, and says so again.
        checks = sum(line.startswith("  ") for line in d.out)
        print(*dict.fromkeys(d.out), f"  {checks} checks, {d.failed} failed", sep="\n")
    print(f"{time.time() - began:.0f} s")
    sys.exit(any(d.failed for d in devices))


if __name__ == "__main__":
    main()
