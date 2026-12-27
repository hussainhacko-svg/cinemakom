#!/usr/bin/env python3
"""Every kind of crash on Android, and the report that arrives for it
(docs/CRASHES.md C3).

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
import gzip
import json
import re
import subprocess
import sys
import threading
import time
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.dont_write_bytecode = True  # no tool/__pycache__
from start_record_test import PKG, Device  # noqa: E402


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


class Reports(Device):
    def __init__(self, serial, dump, only):
        super().__init__(serial)
        self.items = []
        self.port = stand_in(self.items)
        self.dump = dump
        self.only = only

    def online(self, on=True):
        self.adb("reverse", *(["tcp:8900", f"tcp:{self.port}"] if on
                              else ["--remove", "tcp:8900"]))

    def events(self):
        """Without copies: a Java crash can be sent twice with one ID, and the
        relay drops the second (C6)."""
        events = [json.loads(b) for t, b in list(self.items) if t == "event"]
        return list({e["event_id"]: e for e in events}.values())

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
            presses = [["keyevent", "KEYCODE_F1"],
                       ["keyevent", "KEYCODE_F1"] if int(self.api) >= 30
                       else ["tap", "8", "700"]]
            for i in range(10):
                for press in presses if i < 4 else []:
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
            # R8's name for our own files, until the symbols are uploaded (C7).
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
        self.privacy()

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
        top = trace[-1] if trace else {}
        self.check(case, bool(ok), f"{kinds} {tags}, {len(trace)} frames, top "
                   f"{top.get('function')} {top.get('filename') or top.get('package')}"
                   f":{top.get('lineno')}, {e.get('release')}, {when}")

    def privacy(self):
        raw = b"\n".join(b for _, b in self.items)
        self.check("no message in any report", b"SECRET" not in raw, "SECRET-TITLE")
        bad = [k for e in self.events() for k in ("user", "breadcrumbs", "message",
               "request", "server_name", "extra") if e.get(k)]
        ids = [e for e in self.events()
               if ((e.get("contexts") or {}).get("device") or {}).get("id")]
        self.check("no user, ID or breadcrumbs", not bad and not ids, f"{Counter(bad)}")
        kinds = Counter(t for t, _ in self.items)
        twice = kinds["event"] - len(self.events())
        self.check("only events were sent", set(kinds) == {"event"},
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

    def start(self, crash=""):
        self.online() if not self.starts else None
        return super().start(crash)


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("-s", action="append", required=True, metavar="SERIAL=APK")
    p.add_argument("--dump", help="a folder for the reports each device sent")
    p.add_argument("--only", action="append", metavar="CASE",
                   help="home:freeze, for one (repeatable)")
    args = p.parse_args()
    began = time.time()
    devices, threads = [], []
    for pair in args.s:
        serial, apk = pair.split("=", 1)
        devices.append(Reports(serial, args.dump, args.only))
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
