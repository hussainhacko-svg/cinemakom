#!/usr/bin/env python3
"""What makes a release's crash reports readable (docs/CRASHES.md C7, C10).

    tool/crash_symbols.py pack <out.zip> <apk> [apk...]   # right after the build
    tool/crash_symbols.py pack-linux <out.zip> <the AppImage's lib/cinemakom> \
        <libapp.so's debug file> <folders with the unstripped libraries...>
    tool/crash_symbols.py upload <out.zip>                # to Sentry

`pack` takes R8's mapping.txt and the native symbols from the last release
build, and fails unless they are those of exactly these APKs: another build's
would make a trace that reads well and is wrong. Keep the zip: these files
can't be made again. `pack-linux` does the same for the AppImage, inside its
build (linux/appimage/build.sh).

`upload` needs SENTRY_AUTH_TOKEN, SENTRY_ORG and SENTRY_PROJECT. It fetches
sentry-cli, one fixed version checked against its SHA-256.
"""
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import urllib.request
import uuid
import zipfile
from pathlib import Path

OUTPUTS = Path(__file__).resolve().parent.parent / "build/app/outputs"
MAPPING = OUTPUTS / "mapping/release/mapping.txt"
NATIVE = OUTPUTS / "native-debug-symbols/release/native-debug-symbols.zip"
# Sentry ships these two without symbols.
WITHOUT = {"libsentry.so", "libsentry-android.so"}
# Built elsewhere without a build ID: nothing to match them by. A crash inside
# still shows who called it. Any other library must have one.
NO_ID = {"libsqlite3.so", "libcnativeapi.so", "libdatastore_shared_counter.so"}
# The AppImage: Flutter publishes no symbols of its Linux engine, and nativeapi
# comes without. A crash inside still shows who called it.
WITHOUT_LINUX = {"libflutter_linux_gtk.so", "libcnativeapi.so"}

# An update: `--uuid` is hidden in its help, so check that it's still there.
CLI = "https://github.com/getsentry/sentry-cli/releases/download/3.8.4/sentry-cli-Linux-x86_64"
CLI_SHA256 = "a5adb21837465fad4ac0b12648d2f8b82456cd55f2a80c293f6a342ee8b51374"


def fail(why):
    # The first form is how GitHub shows it on the run's page.
    sys.exit(f"{'::error::' if os.environ.get('CI') else 'error: '}{why}")


def mapping_id(release):
    """The same as CrashEvents.nameMapping (Java's UUID.nameUUIDFromBytes)."""
    return str(uuid.UUID(bytes=hashlib.md5(release.encode()).digest(), version=3))


def release_of(apk):
    """`<package>@<version>+<code>`, as Sentry's SDK calls it."""
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
               or Path.home() / "Android/Sdk")
    tools = sorted(sdk.glob("build-tools/*/aapt2"),
                   key=lambda p: [int(n) for n in re.findall(r"\d+", p.parent.name)])
    if not tools:
        fail(f"no aapt2 in {sdk}/build-tools")
    badging = subprocess.run([tools[-1], "dump", "badging", apk], check=True,
                             capture_output=True, text=True).stdout
    name, code, version = re.search(
        r"^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging, re.M).groups()
    return f"{name}@{version}+{code}"


def elf(data):
    """A library's build ID, and whether it has a table of its functions."""
    if data[:4] != b"\x7fELF":
        return None, False
    wide = data[4] == 2
    offset, = struct.unpack_from("<Q" if wide else "<I", data, 40 if wide else 32)
    size, count = struct.unpack_from("<HH", data, 58 if wide else 46)
    build_id, symbols = None, False
    for i in range(count):
        kind, = struct.unpack_from("<I", data, offset + i * size + 4)
        at, length = struct.unpack_from("<QQ" if wide else "<II", data,
                                        offset + i * size + (24 if wide else 16))
        if kind == 2:  # SHT_SYMTAB
            symbols = length > 0
        elif kind == 7:  # SHT_NOTE
            end = at + length
            while at + 12 <= end:
                name, desc, note = struct.unpack_from("<III", data, at)
                start = at + 12 + (name + 3) // 4 * 4
                if note == 3 and data[at + 12:at + 15] == b"GNU":
                    build_id = data[start:start + desc].hex()
                at = start + (desc + 3) // 4 * 4
    return build_id, symbols


def pack(out, apks):
    for path in (MAPPING, NATIVE):
        if not path.is_file():
            fail(f"{path} is missing: is this after a release build?")
    with MAPPING.open() as f:
        r8 = re.search(r"^# pg_map_id: (\w+)$", "".join(f.readline() for _ in range(20)), re.M)
    if not r8:
        fail(f"{MAPPING} doesn't say its ID")
    mark = f"r8-map-id-{r8[1]}".encode()
    releases, wrong, checked = set(), [], 0
    with zipfile.ZipFile(NATIVE) as native:
        there = {name: elf(native.read(name)) for name in native.namelist()}
        for apk in apks:
            releases.add(release_of(apk))
            with zipfile.ZipFile(apk) as z:
                names = z.namelist()
                if not any(mark in z.read(n) for n in names if re.fullmatch(r"classes\d*\.dex", n)):
                    wrong.append(f"{apk}: mapping.txt is another build's")
                libraries = [n for n in names if re.fullmatch(r"lib/[^/]+/[^/]+\.so", n)
                             and Path(n).name not in WITHOUT]
                if not any(n.endswith("/libapp.so") for n in libraries):
                    wrong.append(f"{apk}: no libapp.so")
                for n in libraries:
                    build_id, _ = elf(z.read(n))
                    theirs, symbols = there.get(f"{n.removeprefix('lib/')}.sym", (None, False))
                    if not build_id and Path(n).name in NO_ID:
                        continue
                    checked += 1
                    if not build_id:
                        wrong.append(f"{apk}: {n} has no build ID")
                    elif theirs != build_id:
                        wrong.append(f"{apk}: {n} is {build_id}, the symbols are {theirs or 'missing'}")
                    elif not symbols:
                        wrong.append(f"{n}.sym names no functions")
        if len(releases) != 1:
            wrong.append(f"the APKs aren't one release: {sorted(releases)}")
        if wrong:
            fail("; ".join(wrong))
        release = releases.pop()
        info = {"release": release, "mapping": mapping_id(release), "r8": r8[1]}
        Path(out).parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("info.json", json.dumps(info, indent=1))
            z.write(MAPPING, "mapping.txt")
            for name in native.namelist():
                z.writestr(f"native/{name}", native.read(name))
    print(f"{release}: the mapping and {checked} libraries match {len(apks)} APK(s); "
          f"{out}, {Path(out).stat().st_size >> 20} MB")


def pack_linux(out, app, dart, folders):
    app = Path(app)
    there = {}
    for path in [Path(dart), *(p for f in folders for p in sorted(Path(f).iterdir()))]:
        if path.is_file() and not path.is_symlink():
            build_id, symbols = elf(path.read_bytes())
            if build_id and symbols:
                there[build_id] = path
    version = json.loads((app / "data/flutter_assets/version.json").read_text())
    shipped = [app / "cinemakom", *sorted(p for p in (app / "lib").rglob("*.so*")
                                          if p.is_file() and not p.is_symlink())]
    wrong, found = [], {}
    for path in shipped:
        if path.name in WITHOUT_LINUX:
            continue
        build_id, _ = elf(path.read_bytes())
        if not build_id:
            wrong.append(f"{path.name} has no build ID")
        elif build_id not in there:
            wrong.append(f"no symbols for {path.name}, {build_id}")
        else:
            found[path.name] = there[build_id]
    for name in ("cinemakom", "libapp.so", "libmpv.so.2"):
        if name not in found and not any(w.split(",")[0].endswith(name) for w in wrong):
            wrong.append(f"{name} isn't in {app}")
    if wrong:
        fail("; ".join(wrong))
    release = f"io.github.sharon_xa.cinemakom@{version['version']}+{version['build_number']}"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("info.json", json.dumps({"release": release}, indent=1))
        for name, path in found.items():
            z.write(path, f"native/x86_64/{name}.sym")
    print(f"{release}: symbols for {len(found)} of {len(shipped)} libraries; "
          f"{out}, {Path(out).stat().st_size >> 20} MB")


def upload(packed):
    missing = [k for k in ("SENTRY_AUTH_TOKEN", "SENTRY_ORG", "SENTRY_PROJECT")
               if not os.environ.get(k)]
    if missing:
        fail(f"{', '.join(missing)} not set: this release's crash reports couldn't be read")
    with tempfile.TemporaryDirectory() as tmp:
        cli = Path(tmp, "sentry-cli")
        with urllib.request.urlopen(CLI, timeout=120) as r:
            cli.write_bytes(r.read())
        if hashlib.sha256(cli.read_bytes()).hexdigest() != CLI_SHA256:
            fail("sentry-cli isn't the file we know")
        cli.chmod(0o755)
        with zipfile.ZipFile(packed) as z:
            z.extractall(Path(tmp, "symbols"))
        symbols = Path(tmp, "symbols")
        info = json.loads((symbols / "info.json").read_text())
        uploads = [["debug-files", "upload", "--wait-for", "300", str(symbols / "native")]]
        if "mapping" in info:
            uploads.insert(0, ["proguard", "upload", "--require-one", "--uuid", info["mapping"],
                               str(symbols / "mapping.txt")])
        for args in uploads:
            done = subprocess.run([cli, *args], env={**os.environ, "SENTRY_DISABLE_UPDATE_CHECK": "1"})
            if done.returncode:
                fail(f"sentry-cli {args[0]} upload failed")
    print(f"{info['release']}: uploaded")


if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "pack":
        pack(sys.argv[2], sys.argv[3:])
    elif len(sys.argv) >= 6 and sys.argv[1] == "pack-linux":
        pack_linux(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:])
    elif len(sys.argv) == 3 and sys.argv[1] == "upload":
        upload(sys.argv[2])
    else:
        sys.exit(__doc__)
