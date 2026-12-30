#!/usr/bin/env python3
"""The crash reports and the recovery screen on Linux (docs/CRASHES.md §6.10):
the real app is crashed, frozen and killed in every way, and what arrives at a
stand-in on this PC, through our relay's code, is checked.

    fvm flutter build linux --release --dart-define=CRASH_TEST=true \\
        --dart-define=CRASH_REPORTS=http://key@127.0.0.1:8900/1
    tool/linux_crash_test.py [--only NAME] [--shots build/recovery]
    tool/linux_crash_test.py --app <AppImage> --live   # to the build's own address
    tool/linux_crash_test.py --app <AppImage> --symbols <linux-symbols.zip>
                                                # and crashes inside mpv and FFmpeg
    tool/linux_crash_test.py --app <AppImage> --desktop hyprland|gnome|kde

Nothing shows on this screen and the installed Cinemakom isn't touched: each
part runs in its own invisible compositor (sway, headless), with its own D-Bus
session, HOME and XDG folders. Needs sway, dbus-daemon, grim, wtype and Node
22.13+. ~1 min.

GNOME (on Ubuntu 24.04), KDE's KWin (on Fedora) and Hyprland (on Arch) run in
containers, built from tool/linux_desktops/ the first time; they need more
memory, so fewer parts at once.

The video part needs Cinemana. It plays the first title on Home, then
overwrites the start of one function in the running app's memory, so that mpv
or FFmpeg really crashes there, and checks that the report names it.
"""
import argparse
import glob
import json
import os
import re
import resource
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor

sys.dont_write_bytecode = True
import crash_reports_test as android  # noqa: E402

ID = "io.github.sharon_xa.cinemakom"
HERE = os.path.dirname(os.path.abspath(__file__))
BUNDLE = os.path.join(HERE, "..", "build/linux/x64/release/bundle/cinemakom")
FIELDS = android.FIELDS - {"sdk", "threads", "fingerprint"} | {"user"}
TAGS = {"step", "seconds", "ui", "apk", "language", "commit", "desktop", "gpu"}


class Sway:
    name = "sway"

    def __init__(self, c):
        with open(f"{c.dir}/sway", "w") as f:
            f.write("output HEADLESS-1 resolution 1280x800\ndefault_border none\n")
        c.run_beside(["sway", "-c", f"{c.dir}/sway"], WLR_BACKENDS="headless",
                     WLR_LIBINPUT_NO_DEVICES="1")
        self.c, self.display = c, c.new_display()

    def press(self, keys):
        # Each in its own wtype, or the first is missed as its keyboard comes.
        for key in keys:
            subprocess.run(["wtype", "-s", "200", "-k", key, "-s", "200"], env=self.c.env, check=False)

    def shot(self, path):
        subprocess.run(["grim", path], env=self.c.env, check=False)


class Gnome:
    name = "GNOME"
    KEYS = {"Tab": 0xFF09, "Return": 0xFF0D, "Shift": 0xFFE1}

    def __init__(self, c):
        c.run_beside(["gnome-shell", "--headless", "--wayland", "--no-x11", "--unsafe-mode",
                      "--virtual-monitor", "1280x800"],
                     # It wants a system bus; an empty one will do.
                     DBUS_SYSTEM_BUS_ADDRESS=c.env["DBUS_SESSION_BUS_ADDRESS"])
        self.display = c.new_display()
        from gi.repository import Gio, GLib
        self.GLib = GLib
        self.bus = Gio.DBusConnection.new_for_address_sync(
            c.env["DBUS_SESSION_BUS_ADDRESS"],
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
            | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        remote = "org.gnome.Mutter.RemoteDesktop"

        def ready():
            try:
                self.session = self.call(remote, "/org/gnome/Mutter/RemoteDesktop", remote,
                                         "CreateSession")[0]
                return True
            except GLib.Error:
                return False
        if not c.wait(ready, 20):
            raise RuntimeError("GNOME didn't start: " + open(f"{c.dir}/desktop.log").read()[-2000:])
        self.remote = remote
        self.call(remote, self.session, remote + ".Session", "Start")
        # GNOME starts with its overview over everything.
        c.wait(lambda: self.evaluate("Main.layoutManager._startingUp") == "false", 20)
        self.evaluate("Main.overview.hide()")
        c.wait(lambda: self.evaluate("Main.overview.visible") == "false", 5)
        # The first key is lost: the keyboard comes with it.
        self.press(["Shift"])

    def evaluate(self, code):
        return self.call("org.gnome.Shell", "/org/gnome/Shell", "org.gnome.Shell", "Eval",
                         self.GLib.Variant("(s)", (code,)))[1]

    def call(self, name, path, interface, method, args=None):
        answer = self.bus.call_sync(name, path, interface, method, args, None, 0, 10000, None)
        return answer.unpack()

    def press(self, keys):
        for key in keys:
            for down in (True, False):
                self.call(self.remote, self.session, self.remote + ".Session", "NotifyKeyboardKeysym",
                          self.GLib.Variant("(ub)", (self.KEYS[key], down)))
                time.sleep(0.15)

    def shot(self, path):
        self.call("org.gnome.Shell.Screenshot", "/org/gnome/Shell/Screenshot",
                  "org.gnome.Shell.Screenshot", "Screenshot",
                  self.GLib.Variant("(bbs)", (False, False, path)))


class Kde:
    name = "KDE"
    KEYS = {"Tab": "15", "Return": "28"}

    def __init__(self, c):
        c.run_beside(["kwin_wayland", "--virtual", "--width", "1280", "--height", "800",
                      "--no-lockscreen", "--no-global-shortcuts"],
                     KWIN_WAYLAND_NO_PERMISSION_CHECKS="1", KWIN_SCREENSHOT_NO_PERMISSION_CHECKS="1")
        self.c, self.display = c, c.new_display()

    def press(self, keys):
        subprocess.run(["kde-keys", *(self.KEYS[k] for k in keys)], env=self.c.env, check=False)
        time.sleep(0.2)

    def shot(self, path):
        subprocess.run(["spectacle", "-b", "-n", "-f", "-o", path],
                       env=dict(self.c.env, QT_QPA_PLATFORM="wayland"), check=False, timeout=20,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


class Hyprland(Sway):
    """In a window of an invisible KWin."""
    name = "Hyprland"

    def __init__(self, c):
        under = Kde(c)
        with open(f"{c.dir}/hyprland.lua", "w") as f:
            f.write("hl.config({ misc = { disable_hyprland_logo = true } })\n"
                    "hl.monitor({ output = '', mode = 'preferred', position = 'auto', scale = 1 })\n")
        c.run_beside(["Hyprland", "-c", f"{c.dir}/hyprland.lua"], WAYLAND_DISPLAY=under.display,
                     HYPRLAND_NO_SD_VARS="1", HYPRLAND_NO_SD_NOTIFY="1")
        self.c, self.display = c, c.new_display()


DESKTOPS = {"sway": Sway, "hyprland": Hyprland, "gnome": Gnome, "kde": Kde}


class Computer:
    """An invisible screen, a home folder and a relay of its own."""

    def __init__(self, name, args, language="en", online=True, reports=True):
        self.name, self.args = name, args
        self.dir = tempfile.mkdtemp(prefix=f"cinemakom-{name}-")
        self.runtime = f"{self.dir}/run"
        os.mkdir(self.runtime, 0o700)
        desktop = DESKTOPS[args.desktop]
        self.beside, self.displays = [], set()
        self.app = None
        self.env = {k: v for k, v in os.environ.items()
                    if k not in ("WAYLAND_DISPLAY", "DISPLAY", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE",
                                 "DBUS_SESSION_BUS_ADDRESS")}
        # No sound: this test is silent, also when it plays.
        self.env.update(XDG_RUNTIME_DIR=self.runtime, XDG_CURRENT_DESKTOP=desktop.name,
                        XDG_SESSION_TYPE="wayland", ALSA_CONFIG_PATH="/dev/null",
                        HOME=f"{self.dir}/SECRET-NAME", CINEMAKOM_CRASH_UNLIMITED="1")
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
        try:
            bus = self.run_beside(["dbus-daemon", "--session", "--nofork", "--print-address=1"],
                                  stdout=subprocess.PIPE)
            self.env["DBUS_SESSION_BUS_ADDRESS"] = bus.stdout.readline().decode().strip()
            self.desktop = desktop(self)
            self.env["WAYLAND_DISPLAY"] = self.desktop.display
        except BaseException:
            self.close()
            raise

    def run_beside(self, command, stdout=None, **env):
        log = open(f"{self.dir}/desktop.log", "a")
        self.beside.append(subprocess.Popen(command, env=dict(self.env, **env),
                                            stdout=stdout or log, stderr=log))
        return self.beside[-1]

    def new_display(self):
        """The name of the compositor that just started."""
        def new():
            return [n for n in os.listdir(self.runtime)
                    if re.fullmatch(r"wayland-\d+", n) and n not in self.displays]
        if not self.wait(new, 20):
            raise RuntimeError("no desktop: " + open(f"{self.dir}/desktop.log").read()[-2000:])
        self.displays.add(new()[0])
        time.sleep(0.5)
        return sorted(self.displays)[-1]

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
            [self.args.app],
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
        self.desktop.press(keys)

    def shot(self, name):
        if self.args.shots:
            os.makedirs(self.args.shots, exist_ok=True)
            self.desktop.shot(f"{os.path.abspath(self.args.shots)}/{self.args.desktop}-{name}.png")

    def pid(self):
        """The app's own process: an AppImage's first one is its runtime's."""
        for p in glob.glob("/proc/[0-9]*"):
            try:
                with open(f"{p}/environ") as f:
                    if os.path.basename(os.readlink(f"{p}/exe")) == "cinemakom" and self.dir in f.read():
                        return int(p[6:])
            except OSError:
                pass
        return None

    def threads(self):
        names = []
        for comm in glob.glob(f"/proc/{self.pid()}/task/*/comm"):
            try:
                names.append(open(comm).read().strip())
            except OSError:
                pass
        return names

    def close(self):
        if self.app:
            self.stop()
        for process in reversed(self.beside):
            process.terminate()
            try:
                process.wait(5)
            except subprocess.TimeoutExpired:
                process.kill()
        # Again if the app was still writing as it closed.
        self.wait(lambda: shutil.rmtree(self.dir, ignore_errors=True) or not os.path.exists(self.dir), 5)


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
        c.shot(language)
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
        c.shot(f"{language}-after")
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
        c.shot("sent")
        said.append((len(c.events()) == 1 and not clean(c.events()),
                     f"Send report: {len(c.events())} sent"))
        c.stop()
    finally:
        c.close()
    return said


def stopped(name, args):
    """Stopped for longer than a freeze takes, again and again: not one. Also
    without a system bus, as in WSL: no error to report."""
    c, said = Computer(name, args), []
    try:
        c.env["DBUS_SYSTEM_BUS_ADDRESS"] = "unix:path=/nowhere"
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


class Library:
    """A library of the build, with its functions' names."""

    def __init__(self, packed, name):
        with zipfile.ZipFile(packed) as z:
            self.data = d = z.read(f"native/x86_64/{name}.sym")
        self.name = name
        at, = struct.unpack_from("<Q", d, 40)
        size, count = struct.unpack_from("<HH", d, 58)
        sections = [struct.unpack_from("<IIQQQQIIQQ", d, at + i * size) for i in range(count)]
        self.functions = {}
        for section in sections:
            if section[1] != 2:  # SHT_SYMTAB
                continue
            names = sections[section[6]][4]
            for i in range(section[4], section[4] + section[5], 24):
                word, info, _, where, value, length = struct.unpack_from("<IBBHQQ", d, i)
                if info & 15 == 2 and 0 < where < count and length:
                    start = names + word
                    self.functions[d[start:d.index(b"\0", start)].decode()] = (
                        value, length, value - sections[where][3] + sections[where][4])

    def at(self, offset):
        return next((n for n, (v, length, _) in self.functions.items() if v <= offset < v + length), None)

    def break_function(self, pid, function):
        """The next call of it reads address 0."""
        value, _, at = self.functions[function]
        with open(f"/proc/{pid}/maps") as f:
            base = min(int(line.split("-")[0], 16) for line in f if line.rstrip().endswith(f"/{self.name}"))
        with open(f"/proc/{pid}/mem", "r+b", buffering=0) as memory:
            memory.seek(base + value)
            if memory.read(16) != self.data[at:at + 16]:
                raise RuntimeError(f"{self.name} isn't the build these symbols are of")
            memory.seek(base + value)
            memory.write(bytes.fromhex("8b042500000000"))  # mov eax, [0]


def video(name, args, library, function):
    """A crash inside mpv or FFmpeg while a video plays."""
    c, said = Computer(name, args), []
    try:
        c.start()
        c.wait(lambda: "first-frame" in "".join(c.records()), 15)
        time.sleep(4)
        c.press(*["Tab"] * 7, "Return")
        plays = c.wait(lambda: any(t.startswith("demux") for t in c.threads()), 15)
        time.sleep(5)
        c.shot(name)
        if not plays:
            return [(False, f"no video plays: {c.threads()}")]
        broken = Library(args.symbols, library)
        broken.break_function(c.pid(), function)
        ended = c.wait(lambda: c.app.poll() is not None, 10)
        c.ended = c.app.poll()
        c.stop()
        c.start()
        c.arrives(1)
        time.sleep(2 if args.live else 0.3)
        c.stop()
        if args.live:
            return [(ended, f"{function} in {library}: exit {c.ended}")]
        events = c.events()
        frames = (exception(events[0]).get("stacktrace") or {}).get("frames") or [] if events else []
        known, trace = {library: broken}, []
        for f in reversed(frames):
            package = f.get("package", "?")
            if package not in known:
                try:
                    known[package] = Library(args.symbols, package)
                except KeyError:
                    known[package] = None
            offset = int(f["instruction_addr"], 16) - int(f.get("image_addr", "0"), 16)
            named = known[package] and known[package].at(offset if f is frames[-1] else offset - 1)
            trace.append(f"{package.split('.so')[0]}:{named or hex(offset)}")
        ok = (ended and len(events) == 1 and exception(events[0]).get("type") == "SIGSEGV"
              and trace and trace[0] == f"{library.split('.so')[0]}:{function}" and not clean(events))
        said.append((ok, f"{function}: exit {c.ended}, {len(events)} arrived, {' < '.join(trace)} {clean(events) or ''}"))
    finally:
        c.close()
    return said


def in_container(args):
    """The other desktops: this same test, inside their container."""
    image = f"cinemakom-test-{args.desktop}"
    if subprocess.run(["docker", "image", "inspect", image], capture_output=True).returncode:
        print(f"building {image}")
        folder = f"{HERE}/linux_desktops"
        subprocess.run(["docker", "build", "-q", "-t", image, "-f", f"{folder}/{args.desktop}.Dockerfile",
                        folder], check=True)
    with tempfile.TemporaryDirectory(prefix="cinemakom-app-") as app:
        # An AppImage needs FUSE: unpacked here instead, and started by the
        # same AppRun.
        program = args.app
        if program.endswith(".AppImage"):
            subprocess.run([program, "--appimage-extract"], cwd=app, check=True, stdout=subprocess.DEVNULL)
            program = f"{app}/squashfs-root/AppRun"
        mounts = [f"{os.path.realpath(HERE)}/..:/src:ro", "/etc/passwd:/etc/passwd:ro",
                  f"{app}:{app}:ro" if program != args.app else f"{os.path.dirname(program)}:{os.path.dirname(program)}:ro"]
        extra = [a for n in args.only or [] for a in ("--only", n)] + (["--live"] if args.live else [])
        if args.symbols:
            mounts.append(f"{os.path.abspath(args.symbols)}:/symbols.zip:ro")
            extra += ["--symbols", "/symbols.zip"]
        if args.shots:
            os.makedirs(args.shots, exist_ok=True)
            mounts.append(f"{os.path.abspath(args.shots)}:/shots")
            extra += ["--shots", "/shots"]
        return subprocess.run(
            ["docker", "run", "--rm", "--init", "--network", "host", "--hostname", "secret-host",
             "--shm-size", "1g", "--device", "/dev/dri",
             "--group-add", str(os.stat(glob.glob("/dev/dri/renderD*")[0]).st_gid),
             "--user", f"{os.getuid()}:{os.getgid()}", "-e", "USER=secret-user", "-e", "IN_CONTAINER=1",
             *(a for m in mounts for a in ("-v", m)), image,
             "python3", "/src/tool/linux_crash_test.py", "--app", program,
             "--desktop", args.desktop, "--jobs", str(args.jobs or 2), *extra]).returncode


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--app", default=BUNDLE)
    p.add_argument("--only", action="append", metavar="NAME")
    p.add_argument("--shots", metavar="FOLDER")
    p.add_argument("--live", action="store_true",
                   help="only crash it, sending to the build's own address")
    p.add_argument("--desktop", choices=DESKTOPS, default="sway")
    p.add_argument("--symbols", metavar="ZIP", help="this build's, for the video part")
    p.add_argument("--jobs", type=int, help="parts at once")
    args = p.parse_args()
    # No core dumps (1 is the kernel's word for that): writing one takes
    # seconds, and the desktop would tell the person of each crash.
    resource.setrlimit(resource.RLIMIT_CORE, (1, 1))
    args.app = os.path.abspath(args.app)
    if args.desktop != "sway" and "IN_CONTAINER" not in os.environ:
        sys.exit(in_container(args))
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
    if args.symbols:
        for library, function in (("libavcodec.so.62", "ff_decode_get_packet"),
                                  ("libavformat.so.62", "mov_read_packet"),
                                  ("libmpv.so.2", "write_video"),
                                  ("libmpv.so.2", "mpv_render_context_render")):
            parts[f"video-{function}"] = lambda n, a=library, b=function: video(n, args, a, b)
    began, failed = time.time(), 0
    chosen = [n for n in parts if not args.only or n in args.only]

    def run(part):
        try:
            return parts[part](part)
        except Exception as e:
            return [(False, f"the test itself: {type(e).__name__}: {e}")]
    with ThreadPoolExecutor(args.jobs or 4) as pool:
        for name, said in zip(chosen, pool.map(run, chosen)):
            print(name)
            for ok, what in said:
                failed += not ok
                print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    print(f"{failed} failed, {time.time() - began:.0f} s")
    sys.exit(failed > 0)


if __name__ == "__main__":
    main()
