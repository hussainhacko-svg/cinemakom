#!/usr/bin/env python3
"""Every kind of crash on Android, and the report that arrives for it
(docs/CRASHES.md C3, C4).

    fvm flutter build apk --release --split-per-abi --dart-define=CRASH_TEST=true \\
        --dart-define=CRASH_REPORTS=http://key@127.0.0.1:8900/1
    tool/crash_reports_test.py -s emulator-5554=<x86_64 APK> -s <phone>=<arm APK>

Devices run side by side, each with its own stand-in for the relay on this PC
(`adb reverse`), so nothing goes to the internet. The app is "Cinemakom Crash
Test", a package of its own: it's reinstalled, and `adb uninstall` removes it
afterwards. On a real device nothing else is touched; on an emulator (root) a
kill on screen is tried too.
"""
import argparse
import atexit
import gzip
import json
import os
import re
import subprocess
import sys
import threading
import time
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.dont_write_bytecode = True  # no tool/__pycache__
from crash_symbols import mapping_id  # noqa: E402
from start_record_test import PKG, Device  # noqa: E402


# Every field a report may have (docs/CRASHES.md §5.3).
FIELDS = {"event_id", "timestamp", "platform", "level", "release", "dist", "environment",
          "sdk", "tags", "contexts", "exception", "threads", "debug_meta", "breadcrumbs",
          "fingerprint"}
TAGS = {"step", "seconds", "memory_mb", "ui", "apk", "language", "commit",
        "low_ram"}


def stand_in(reports):
    """Answers like the relay and adds every item it's sent to [reports]."""
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            if self.headers.get("Transfer-Encoding") == "chunked":
                body = b""
                while n := int(self.rfile.readline().strip(), 16):
                    body += self.rfile.read(n)
                    self.rfile.readline()
                self.rfile.readline()
            else:
                body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            if self.headers.get("Content-Encoding") == "gzip":
                body = gzip.decompress(body)
            _, _, rest = body.partition(b"\n")
            while rest.strip():
                head, _, rest = rest.partition(b"\n")
                head = json.loads(head)
                n = head.get("length")
                item = rest[:n] if n is not None else rest.partition(b"\n")[0]
                rest = rest[len(item):].lstrip(b"\n")
                reports.append((head["type"], item))
            self.send_response(200)
            self.send_header("Content-Length", "2")
            self.end_headers()
            self.wfile.write(b"{}")

        def log_message(self, *_):
            pass
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_port


def exception(event):
    values = (event.get("exception") or {}).get("values") or [{}]
    # What was thrown last is named last; a start's own is wrapped in others.
    return values[-1], [v.get("type") for v in values]


def relay(port):
    """Our relay (relay/worker.js, C6) in front of the stand-in."""
    script = os.path.join(os.path.dirname(__file__), "..", "relay", "local.js")
    run = subprocess.Popen(["node", script, "0", f"http://real@127.0.0.1:{port}/2"],
                           stdout=subprocess.PIPE, text=True)
    atexit.register(run.terminate)
    return int(run.stdout.readline())


class Reports(Device):
    def __init__(self, serial, dump, only, through_relay=False):
        super().__init__(serial)
        self.items = []
        self.port = stand_in(self.items)
        if through_relay:
            self.port = relay(self.port)
        self.relayed = through_relay
        self.dump = dump
        self.only = only
        self.limited = False

    def front(self):
        """Whether the app is what's on screen (`mResumedActivity` before
        Android 10, `topResumedActivity` since)."""
        # A TCL TV keeps a second, old `mCurrentFocus`.
        return PKG in self.sh("dumpsys activity activities | grep ResumedActivity")

    def sh(self, command):
        """A key goes to our app or nowhere: after a crash the launcher is in
        front, and on someone's TV it would open what's under the focus."""
        if command.startswith("input keyevent KEYCODE_DPAD") and not self.front():
            return ""
        return super().sh(command)

    def online(self, on=True):
        self.adb("reverse", *(["tcp:8900", f"tcp:{self.port}"] if on
                              else ["--remove", "tcp:8900"]))

    def events(self):
        """Without copies: a Java crash can be sent twice with one ID, and the
        relay drops the second (C6)."""
        events = [json.loads(b) for t, b in list(self.items) if t == "event"]
        return list({e["event_id"]: e for e in events}.values())

    def press(self, label, seconds=20, scroll=False):
        """Presses what TalkBack would call [label]; False if it never came."""
        end = time.time() + seconds
        while time.time() < end:
            self.sh("uiautomator dump /sdcard/ui.xml")
            screen = self.sh("cat /sdcard/ui.xml; rm -f /sdcard/ui.xml")
            found = re.search(rf'(?:text|content-desc)="{label}[^"]*"[^>]*'
                              r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', screen)
            if found:
                a, b, c, d = map(int, found.groups())
                # As it's held now: `wm size` tells a tablet's upright one.
                h = max(int(y) for y in re.findall(r"\]\[\d+,(\d+)\]", screen))
                # Not under the tab bar.
                if not scroll or (b + d) / 2 < h * 0.8:
                    self.sh(f"input tap {(a + c) // 2} {(b + d) // 2}")
                    return True
            if scroll:
                self.sh("input swipe 300 900 300 500 300")
                time.sleep(0.6)
        return False

    def walk(self, label):
        """The TV's Settings with a remote: from Home's Play up to the tabs,
        along to the last one, then down to the row [label], and OK."""
        self.sh("input keyevent KEYCODE_DPAD_UP")
        for _ in range(4):
            self.sh("input keyevent KEYCODE_DPAD_RIGHT")
        self.sh("input keyevent KEYCODE_DPAD_CENTER")
        time.sleep(1.5)
        for _ in range(40):
            self.sh("input keyevent KEYCODE_DPAD_DOWN")
            self.sh("uiautomator dump /sdcard/ui.xml")
            screen = self.sh("cat /sdcard/ui.xml; rm -f /sdcard/ui.xml")
            if any(re.search(rf'(?:text|content-desc)="{label}', node)
                   for node in re.findall(r'<node[^>]*focused="true"[^>]*>', screen)):
                self.sh("input keyevent KEYCODE_DPAD_CENTER")
                return True
        return False

    def switch(self, now, then):
        """Settings → Help → Send crash reports, by hand."""
        self.close_notice()
        self.start()
        time.sleep(3)
        self.close_notice()
        gap = r"(?:&#10;|, |\s)*"
        if self.tv:
            done = self.walk(f"Send crash reports{gap}{now}")
        else:
            done = (self.press("Settings") and
                    self.press(f"Send crash reports{gap}{now}", 60, scroll=True))
        time.sleep(2)
        self.sh("uiautomator dump /sdcard/ui.xml")
        done = done and bool(re.search(f"Send crash reports{gap}{then}",
                                       self.sh("cat /sdcard/ui.xml; rm -f /sdcard/ui.xml")))
        return done

    def alive(self):
        return bool(self.sh(f"pidof {PKG}"))

    def close_notice(self):
        """Before Android 9 "has stopped" can't be switched off, and stays in
        front of the next start, even of another run."""
        if int(self.sh("getprop ro.build.version.sdk")) < 28:
            self.tap("Close app|OK|إغلاق التطبيق")

    def tap(self, words):
        self.sh("uiautomator dump /sdcard/ui.xml")
        found = re.search(rf'text="(?:{words})"[^>]*bounds="\[(\d+),(\d+)\]'
                          r'\[(\d+),(\d+)\]"',
                          self.sh("cat /sdcard/ui.xml; rm -f /sdcard/ui.xml"))
        if found:
            a, b, c, d = map(int, found.groups())
            self.sh(f"input tap {(a + c) // 2} {(b + d) // 2}")

    def crash(self, case, dies=True):
        """One start that goes wrong; waits until it has."""
        self.start(case)
        if case.endswith("freeze"):
            # Android notices when a second press waits behind the first, and
            # `input` itself waits for the app: each on its own. A key that
            # does nothing; before Android 11 a tap must wait behind it, at
            # the edge, or it presses Close before Sentry has looked.
            # Not F1 on a TV: on a TCL it opens their own app over ours, with
            # terms to agree to.
            key = "KEYCODE_DPAD_LEFT" if self.tv else "KEYCODE_F1"
            presses = [["keyevent", key],
                       ["keyevent", key] if int(self.api) >= 30
                       else ["tap", "8", "700"]]
            for i in range(10):
                for press in presses if i < 4 and self.front() else []:
                    subprocess.Popen(["adb", "-s", self.serial, "shell", "input", *press],
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                time.sleep(1.5)
                # Force-stopped, it would be a normal exit to Android.
                if not self.root:
                    self.tap("Close app|Close|إغلاق التطبيق|إغلاق")
                if not self.alive():
                    break
            time.sleep(1)
        elif dies:
            # Only this start's crash: an older one is still in the log.
            self.wait(lambda: not self.alive() or "FATAL EXCEPTION" in self.sh(
                "logcat -d -s AndroidRuntime:E cinemakom:I").partition(self.mark)[2], 15)
        else:
            time.sleep(5)

    def cases(self):
        old = int(self.api) < 30
        wanted = [
            # case, type, step, a file or function its trace must have, dies
            # R8's name for our own files: Sentry reads them with the mapping (C7).
            ("process:throw", "IllegalStateException", "process", "r8-map-id", True),
            ("plugins:throw", "IllegalStateException", "plugins", "r8-map-id", True),
            ("dart:throw", "StateError", "dart", "crash_test.dart", False),
            ("run:throw", "StateError", "run", "crash_test.dart", False),
            ("home:throw", "StateError", "home", "crash_test.dart", False),
            ("home:signal", "SIGSEGV", "home", None, True),
            ("home:freeze", "ApplicationNotResponding", "home", None, True),
        ]
        if self.root and not old:
            wanted.append(("home:kill", "Killed", "home", None, True))
            # As on a device that can't tell a low-memory kill from others.
            self.sh("setprop persist.sys.lmk.reportkills false")
        if self.only:
            wanted = [w for w in wanted if w[0] in self.only]
        for case, kind, step, where, dies in wanted:
            if case.endswith("freeze") and self.root:
                # Before Android 11 an ANR is seen only while it's on screen.
                self.sh(f"settings put global hide_error_dialogs {int(not old)}")
            seen = len(self.events())
            self.crash(case, dies)
            early = len(self.events()) > seen
            self.close_notice()
            self.start()
            self.wait(lambda: len(self.events()) > seen, 15)
            time.sleep(2.5)  # a second copy would come about now
            self.judge(case, self.events()[seen:], kind, step, where,
                       "before the next start" if early else "at the next start")
            if self.root:
                # Or "keeps stopping" is still there in the next run.
                self.sh("settings put global hide_error_dialogs 1")
        if self.only:
            return self.privacy()
        # Without a network they wait, and arrive once.
        seen = len(self.events())
        self.online(False)
        self.crash("plugins:throw")
        self.crash("home:signal")
        self.start()
        time.sleep(4)
        nothing = len(self.events()) == seen
        self.online()
        self.start()
        self.wait(lambda: len(self.events()) >= seen + 2, 20)
        time.sleep(3)
        kinds = [exception(e)[1] for e in self.events()[seen:]]
        self.check("no network, then network", nothing and len(kinds) == 2 and
                   all(sum(t in k for k in kinds) == 1
                       for t in ("IllegalStateException", "SIGSEGV")),
                   f"arrived {kinds}")
        self.off_and_on()
        self.limits()
        self.privacy()

    def off_and_on(self):
        """Off in Settings: nothing is sent, not even what was waiting or
        what happened meanwhile, also once it's on again."""
        self.online(False)
        self.crash("home:signal")
        self.start()
        time.sleep(3)
        seen = len(self.events())
        off = self.switch("On", "Off")
        self.online()
        self.crash("home:throw", dies=False)
        self.crash("home:signal")
        self.start()
        time.sleep(4)
        while_off = len(self.events()) - seen
        on = self.switch("Off", "On")
        time.sleep(2)
        self.start()
        time.sleep(5)
        old = len(self.events()) - seen
        self.crash("home:throw", dies=False)
        self.wait(lambda: len(self.events()) > seen + old, 10)
        self.check("off in Settings, then on", off and on and not while_off and not old
                   and len(self.events()) == seen + 1,
                   f"pressed {off} {on}; {while_off} while off, {old} old ones after, "
                   f"{len(self.events()) - seen - old} new")

    def limits(self):
        """As for everyone: the same crash once a day."""
        self.limited = True
        seen = len(self.events())
        for case, dies in [("home:throw", False), ("home:signal", True)] * 2:
            self.crash(case, dies)
        self.start()
        time.sleep(5)
        kinds = Counter(exception(e)[0].get("type") for e in self.events()[seen:])
        self.check("the same crash once a day", kinds == {"StateError": 1, "SIGSEGV": 1},
                   f"two of each: {dict(kinds)} arrived")
        self.limited = False

    def judge(self, case, got, kind, step, where, when):
        if len(got) != 1:
            self.check(case, False, f"{len(got)} reports: "
                       f"{[(exception(e)[1], e.get('tags')) for e in got]}")
            if not got:
                return
        e = got[0]
        last, kinds = exception(e)
        trace = (last.get("stacktrace") or {}).get("frames") or []
        if not trace:
            trace = [f for t in (e.get("threads") or {}).get("values") or []
                     for f in (t.get("stacktrace") or {}).get("frames") or []]
        tags = e.get("tags") or {}
        ok = (kind == last.get("type") and tags.get("step") == step and "seconds" in tags
              and (where is None or where in json.dumps(trace[-1:])) and (trace or kind == "Killed")
              and "@" in (e.get("release") or ""))
        # Without its library's name Sentry can't read a native frame.
        nameless = [f for f in trace if f.get("platform") == "native" and not f.get("package")]
        ours = [f for f in trace if "base.apk" in str(f.get("package"))]
        if kind == "ApplicationNotResponding" and int(self.api) >= 30:
            ok = ok and ours and all((f.get("addr_mode") or "").startswith("rel:") for f in ours)
        ok = ok and not nameless
        top = trace[-1] if trace else {}
        self.check(case, bool(ok), f"{kinds} {tags}, {len(trace)} frames, {len(nameless)} without a library, top "
                   f"{top.get('function')} {top.get('filename') or top.get('package')}"
                   f":{top.get('lineno')}, {e.get('release')}, {when}")

    def privacy(self):
        raw = b"\n".join(b for _, b in self.items)
        self.check("no message in any report", b"SECRET" not in raw, "SECRET-TITLE")
        # The relay adds an address that's nowhere, or Sentry adds the city.
        nowhere = {"ip_address": "0.0.0.0"} if self.relayed else None
        bad = [k for e in self.events() for k in e if k not in FIELDS and e[k]
               and (k, e[k]) != ("user", nowhere)]
        bad += ["no address"] * sum(e.get("user") != nowhere for e in self.events())
        for e in self.events():
            crumbs = e.get("breadcrumbs") or []
            crumbs = crumbs.get("values") if isinstance(crumbs, dict) else crumbs
            bad += [c["message"] for c in crumbs
                    if not re.fullmatch(r"[a-z]+( [A-Za-z]+)?( \d{1,6})?", c["message"])
                    or [k for k in c if c[k] and k not in
                        ("timestamp", "message", "category", "level", "type")]]
            bad += [k for k in e.get("contexts") or {} if k not in ("device", "os", "app", "trace")]
            bad += [k for k in e.get("tags") or {} if k not in TAGS]
        for path in (b"/data/", b"/storage/", b"~~", b"registers"):
            bad += [path.decode()] * raw.count(path)
        noted = sum(bool(e.get("breadcrumbs")) for e in self.events())
        ids = [e for e in self.events()
               if ((e.get("contexts") or {}).get("device") or {}).get("id")]
        self.check("only what's allowed", not bad and not ids and noted,
                   f"{dict(Counter(bad))}, {noted} of {len(self.events())} have notes, the "
                   f"largest is {max(len(b) for _, b in self.items) // 1024} KB")
        unnamed = [exception(e)[0].get("type") for e in self.events() if [
            i.get("uuid") for i in (e.get("debug_meta") or {}).get("images") or []
            if i.get("type") == "proguard"] != [mapping_id(e.get("release") or "")]]
        self.check("each names its version's mapping", not unnamed, f"{unnamed} don't")
        kinds = Counter(t for t, _ in self.items)
        twice = kinds["event"] - len(self.events())
        self.check("only events were sent", set(kinds) == {"event"} and
                   not (self.relayed and twice),
                   f"{dict(kinds)}, {twice} sent twice with the same ID")
        if self.dump:
            with open(f"{self.dump}/{self.serial.replace(':', '_')}.json", "w") as f:
                json.dump(self.events(), f, indent=1)

    def run(self, apk):
        self.close_notice()
        super().run(apk)
        self.close_notice()
        self.online(False)
        if self.root:
            self.sh("settings put global hide_error_dialogs 1; "
                    "setprop persist.sys.lmk.reportkills true")
        self.sh("setprop debug.cinemakom.crash.unlimited ''")

    def start(self, crash=""):
        self.online() if not self.starts else None
        self.sh(f"setprop debug.cinemakom.crash.unlimited {int(not self.limited)}")
        return super().start(crash)


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("-s", action="append", required=True, metavar="SERIAL=APK")
    p.add_argument("--dump", help="a folder for the reports each device sent")
    p.add_argument("--only", action="append", metavar="CASE",
                   help="home:freeze, for one (repeatable)")
    p.add_argument("--relay", action="store_true",
                   help="through relay/worker.js, on this PC too (needs Node 22.13+)")
    args = p.parse_args()
    began = time.time()
    devices, threads = [], []
    for pair in args.s:
        serial, apk = pair.split("=", 1)
        devices.append(Reports(serial, args.dump, args.only, args.relay))
        threads.append(threading.Thread(target=devices[-1].run, args=(apk,)))
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    for d in devices:
        print(*d.out, f"  {len(d.out) - 1} checks, {d.failed} failed", sep="\n")
    print(f"{time.time() - began:.0f} s")
    sys.exit(any(d.failed for d in devices))


if __name__ == "__main__":
    main()
