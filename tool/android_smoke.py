#!/usr/bin/env python3
"""A smoke test of a release APK on a real Android phone, through adb only:
what no integration test can check, since those run debug or profile builds
(no R8 shrinking, no release signing).

  tool/android_smoke.py <apk> [-s <serial>] [--out <dir>] [--fresh] [--replace]

It installs the APK, starts the app as a user would (cold start time from
`am start -W`), and drives it through uiautomator (Flutter's accessibility
tree): first launch in English (only with --fresh or no data), Home and a
scroll, a title page, 12 s of playback (ExoPlayer's video decoder must
start), back, every tab, and Home in landscape. A screenshot of each step
goes to --out (default build/smoke). It fails on a crash, a Flutter error,
an R8 symptom (a class, method or field missing; a plugin not registered)
or a step whose screen never came.

--fresh clears the app's data first (pm clear): it wipes the library and
downloads. --replace uninstalls first when the installed app is signed with
another key (a debug or profile build), which wipes its data too. The phone
must be unlocked, awake and left alone while it runs (~2 minutes).
"""
import argparse, os, re, subprocess, sys, time
import xml.etree.ElementTree as ET

PKG = "io.github.sharon_xa.cinemakom"
ADB = os.path.expanduser("~/Android/Sdk/platform-tools/adb")
# Lines that mean the release build is broken. R8 removing something a
# plugin reaches by reflection shows as one of the missing-class errors.
BAD = re.compile(
    r"FATAL EXCEPTION|E/flutter|Unhandled Exception|ClassNotFoundException|"
    r"NoSuchMethodError|NoSuchFieldError|NoClassDefFoundError|"
    r"MissingPluginException|Abort message|has died.*" + re.escape(PKG))


class Smoke:
    def __init__(self, serial, out):
        self.serial, self.out = serial, out
        self.failures, self.notes = [], []
        os.makedirs(out, exist_ok=True)

    def adb(self, *args, check=False, timeout=60):
        cmd = [ADB] + (["-s", self.serial] if self.serial else []) + list(args)
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        if check and r.returncode:
            sys.exit(f"adb {' '.join(args)}: {r.stdout}{r.stderr}")
        return r.stdout + r.stderr

    def sh(self, cmd, **kw):
        return self.adb("shell", cmd, **kw)

    # The screen through uiautomator. Flutter turns its semantics on when
    # uiautomator asks, so labels are what TalkBack would read.
    def nodes(self):
        for _ in range(3):
            self.sh("uiautomator dump /sdcard/smoke.xml >/dev/null 2>&1")
            raw = self.adb("exec-out", "cat /sdcard/smoke.xml")
            if raw.lstrip().startswith("<?xml"):
                try:
                    root = ET.fromstring(raw[raw.index("<?xml"):])
                    return list(root.iter("node"))
                except ET.ParseError:
                    pass
            time.sleep(1)
        return []

    @staticmethod
    def label(n):
        return (n.get("content-desc") or "") + "\n" + (n.get("text") or "")

    @staticmethod
    def box(n):
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.get("bounds", "[0,0][0,0]")))
        return x1, y1, x2, y2

    def find(self, pattern, nodes=None, clickable=None):
        rx = re.compile(pattern, re.I | re.S)
        for n in nodes if nodes is not None else self.nodes():
            if rx.search(self.label(n)) and (
                    clickable is None or (n.get("clickable") == "true") == clickable):
                x1, y1, x2, y2 = self.box(n)
                if x2 > x1 and y2 > y1:
                    return n
        return None

    def wait(self, pattern, seconds=20, clickable=None):
        end = time.time() + seconds
        while time.time() < end:
            self.allow_permission()
            if (n := self.find(pattern, clickable=clickable)) is not None:
                return n
            time.sleep(1)
        return None

    def tap(self, n):
        x1, y1, x2, y2 = self.box(n)
        self.sh(f"input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")

    def allow_permission(self):
        """Answers Android's own dialogs (notifications, full screen) if up."""
        for n in self.nodes():
            if n.get("resource-id", "").endswith("permission_allow_button"):
                self.tap(n)
                self.notes.append("answered a permission dialog (Allow)")
                time.sleep(1)
                return
            # Android 8's own hint, over the first full-screen page
            if self.label(n).strip().upper() == "GOT IT":
                self.tap(n)
                time.sleep(1)
                return

    def shot(self, name):
        path = os.path.join(self.out, f"{name}.png")
        with open(path, "wb") as f:
            f.write(subprocess.run(
                [ADB] + (["-s", self.serial] if self.serial else []) +
                ["exec-out", "screencap", "-p"], capture_output=True).stdout)
        return path

    def step(self, name, ok, detail=""):
        print(f"  {'ok  ' if ok else 'FAIL'} {name}{': ' + detail if detail else ''}")
        if not ok:
            self.failures.append(name)
            self.shot(f"fail-{name.replace(' ', '-')}")
        return ok

    def swipe_up(self):
        """A finger flick up the middle of the screen."""
        m = re.search(r"(\d+)x(\d+)\s*$", self.sh("wm size").strip())
        w, h = (int(m.group(1)), int(m.group(2))) if m else (1080, 2400)
        self.sh(f"input swipe {w // 2} {h * 3 // 4} {w // 2} {h // 4} 300")

    def alive(self):
        return bool(self.sh(f"pidof {PKG}").strip())

    def posters(self):
        """The posters TalkBack can press ("Tenet, 2020 · Action"), whole on
        screen, top first."""
        rx = re.compile(r"^[^\n]+, (19|20)\d\d · ")
        out = []
        for n in self.nodes():
            x1, y1, x2, y2 = self.box(n)
            if (n.get("clickable") == "true" and rx.search(self.label(n))
                    and y2 - y1 > 1.25 * (x2 - x1)):
                out.append(n)
        return sorted(out, key=lambda n: (self.box(n)[1], self.box(n)[0]))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("apk")
    ap.add_argument("-s", "--serial")
    ap.add_argument("--out", default="build/smoke")
    ap.add_argument("--fresh", action="store_true")
    ap.add_argument("--replace", action="store_true")
    a = ap.parse_args()
    s = Smoke(a.serial, a.out)

    print(f"install {os.path.basename(a.apk)}")
    r = s.adb("install", "-r", a.apk, timeout=300)
    if "INSTALL_FAILED_UPDATE_INCOMPATIBLE" in r or "INSTALL_FAILED_VERSION_DOWNGRADE" in r:
        if not a.replace:
            sys.exit("The installed app has another signature or a newer version: "
                     "--replace uninstalls it first (wiping its data).")
        s.adb("uninstall", PKG)
        r = s.adb("install", a.apk, timeout=300)
    if "Success" not in r:
        sys.exit(f"install failed: {r.strip()}")
    if a.fresh:
        # Android restores the app's backed-up data a few seconds after an
        # install (Auto Backup): clear it after that, or it comes back.
        time.sleep(8)
        s.sh(f"pm clear {PKG}")
    rotation = (s.sh("settings get system accelerometer_rotation").strip(),
                s.sh("settings get system user_rotation").strip())
    s.sh("settings put system accelerometer_rotation 0")
    s.sh("settings put system user_rotation 0")
    s.sh("input keyevent KEYCODE_WAKEUP")
    s.adb("logcat", "-c")
    log = open(os.path.join(a.out, "logcat.txt"), "w")
    cat = subprocess.Popen([ADB] + (["-s", a.serial] if a.serial else []) +
                           ["logcat", "-v", "time"], stdout=log, stderr=subprocess.STDOUT)
    try:
        s.sh(f"am force-stop {PKG}")
        start = s.sh(f"am start -W -n {PKG}/.MainActivity")
        total = re.search(r"TotalTime: (\d+)", start)
        s.step("cold start", total is not None, f"{total.group(1)} ms" if total else start.strip())

        first = s.wait(r"Choose your language|^Home", 30)
        if first is not None and re.search("Choose your language", s.label(first), re.I):
            s.shot("00-language")
            if (en := s.find(r"^English")) is not None:
                s.tap(en)
                time.sleep(0.5)
            if (go := s.wait(r"^Continue", 5)) is not None:
                s.tap(go)
            s.step("first launch, English", go is not None)
        home = s.wait(r"^Home", 30)
        s.step("Home", home is not None)
        time.sleep(4)  # rows and posters load
        s.shot("01-home")
        s.swipe_up()
        time.sleep(1.5)
        s.swipe_up()
        time.sleep(2)
        s.shot("02-home-scrolled")
        posters = s.posters()
        s.step("Home's posters", len(posters) >= 3, f"{len(posters)} on screen")

        # Plays posters in turn until one starts: a file the CDN refuses
        # (a 5xx or 403) is the server's fault, not the app's, so it's noted
        # and the next poster tried.
        played = None
        for attempt, poster in enumerate(posters[:3]):
            title = s.label(poster).split(",")[0].strip()
            s.tap(poster)
            time.sleep(3)  # Home's own Play goes with the route change
            play = s.wait(r"^(Play|Resume)", 20, clickable=True)
            s.shot(f"03-title-{attempt + 1}")
            if not s.step(f"title page ({title})", play is not None):
                break
            log.flush()
            before = os.path.getsize(os.path.join(a.out, "logcat.txt"))
            s.tap(play)
            time.sleep(12)
            s.allow_permission()
            s.shot(f"04-player-{attempt + 1}")
            log.flush()
            with open(os.path.join(a.out, "logcat.txt"), errors="replace") as f:
                f.seek(before)
                txt = f.read()
            decoder = re.search(
                r"((?:c2|OMX)\.[\w.]+\.(?:avc|hevc|h264|h265|av1|vp9)\.decoder)", txt)
            refused = re.search(r"Response code: (\d+)", txt)
            if decoder and s.alive():
                played = (title, decoder.group(1))
            elif refused:
                s.notes.append(f"{title}: the CDN answered {refused.group(1)} "
                               "(the server's fault); trying the next poster")
            for _ in range(2):
                s.sh("input keyevent KEYCODE_BACK")
                time.sleep(2)
            if played or not refused:
                break
        s.step("playback", played is not None,
               f"{played[0]}, {played[1]}" if played else "no video decoder")

        for tab in ["Search", "Library", "Downloads", "Settings", "Home"]:
            n = s.wait(rf"^{tab}", 10, clickable=True)
            if s.step(f"tab {tab}", n is not None):
                s.tap(n)
                time.sleep(2.5)
                s.shot(f"05-tab-{tab.lower()}")

        s.sh("settings put system user_rotation 1")
        time.sleep(3)
        s.shot("06-landscape-home")
        s.step("landscape", s.alive() and s.find(r"^Home") is not None)
        s.sh("settings put system user_rotation 0")
        time.sleep(2)
        s.step("still running", s.alive())
    finally:
        s.sh(f"settings put system accelerometer_rotation {rotation[0] or 1}")
        if rotation[1] and rotation[1] != "null":
            s.sh(f"settings put system user_rotation {rotation[1]}")
        cat.terminate()
        log.close()

    pid_lines = []
    with open(os.path.join(a.out, "logcat.txt"), errors="replace") as f:
        lines = f.readlines()
    pids = set(re.findall(rf"Start proc (\d+):{re.escape(PKG)}", "".join(lines)))
    for l in lines:
        own = any(f"( {p})" in l or f"({p})" in l for p in pids)
        if BAD.search(l) and (own or PKG in l or "E/flutter" in l):
            pid_lines.append(l.rstrip())
    s.step("no crash or R8 errors in logcat", not pid_lines,
           f"{len(pid_lines)} lines" if pid_lines else "")
    for l in pid_lines[:15]:
        print("      " + l[:200])
    for n in s.notes:
        print(f"  note: {n}")
    print(f"screenshots and logcat in {a.out}")
    print("PASSED" if not s.failures else f"FAILED: {', '.join(s.failures)}")
    sys.exit(1 if s.failures else 0)


if __name__ == "__main__":
    main()
