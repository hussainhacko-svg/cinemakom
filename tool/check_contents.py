#!/usr/bin/env python3
"""Fails if a release build holds something its platform doesn't use
(docs/OPTIMIZATION.md Z3):

  tool/check_contents.py <apk | AppImage | build folder> [...]

A build folder is Linux's bundle (build/linux/x64/release/bundle) or Windows's
Release folder. A package that comes back usually does so through another
package's update: `fvm flutter pub deps` says whose. To let something in on
purpose, change the lists here.
"""
import fnmatch
import os
import subprocess
import sys
import tempfile
import zipfile

# Files that must not be there: (pattern, what it is).
ANDROID_FILES = [
    ("lib/*/libcnativeapi.so", "nativeapi, the desktop window library"),
    ("lib/*/libmpv.so", "mpv: Android plays with ExoPlayer"),
    ("*/app_icon_256.png", "Linux's window icon"),
]
DESKTOP_FILES = [
    ("*volume_controller*", "volume_controller: only the phone's gestures change the volume"),
    ("*share_plus*", "share_plus: only phones have a share sheet"),
    ("*screen_brightness*", "screen_brightness: only the phone's gestures change it"),
]
WINDOWS_FILES = DESKTOP_FILES + [
    ("*zlib.dll", "ANGLE's zlib, which nothing loads"),
    ("*/app_icon_256.png", "Linux's window icon"),
]

# Texts in the code. R8 renames classes, so these are ones they contain.
ANDROID_CODE = [
    (b"#EXTM3U", "ExoPlayer's HLS"),
    (b"urn:mpeg:dash", "ExoPlayer's DASH"),
    (b"RTSP/1.0", "ExoPlayer's RTSP"),
    (b"SmoothStreamingMedia", "ExoPlayer's SmoothStreaming"),
    (b"file_selector_android", "file_selector's Android part"),
    (b"dev.fluttercommunity.plus/share", "share_plus"),
    (b"com.kurenai7968.volume_controller", "volume_controller"),
]
# The TV UI's root (lib/tv/tv_app.dart): in every APK, in no desktop app.
TV_UI = b"TvApp"


class Build:
    """The files of an APK, an unpacked AppImage or a folder."""

    def __init__(self, path):
        self.path = path
        self.zip = zipfile.ZipFile(path) if path.endswith(".apk") else None
        self.unpacked = None
        self.root = path
        if path.endswith(".AppImage"):
            self.unpacked = tempfile.TemporaryDirectory()
            subprocess.run([os.path.abspath(path), "--appimage-extract"], check=True,
                           cwd=self.unpacked.name, stdout=subprocess.DEVNULL)
            self.root = os.path.join(self.unpacked.name, "squashfs-root/usr/lib/cinemakom")
        if self.zip:
            self.names = self.zip.namelist()
        else:
            self.names = [os.path.relpath(os.path.join(d, f), self.root).replace(os.sep, "/")
                          for d, _, files in os.walk(self.root) for f in files]

    def read(self, pattern):
        """Every file of that name, or it says so: a check of nothing passes."""
        found = fnmatch.filter(self.names, pattern)
        if not found:
            sys.exit(f"error: no {pattern} in {self.path}")
        for name in found:
            if self.zip:
                yield self.zip.read(name)
            else:
                with open(os.path.join(self.root, name), "rb") as f:
                    yield f.read()


def problems(path):
    build = Build(path)
    windows = "cinemakom.exe" in build.names
    files = ANDROID_FILES if build.zip else WINDOWS_FILES if windows else DESKTOP_FILES
    for pattern, what in files:
        for name in fnmatch.filter(build.names, pattern):
            yield f"{name} ({what})"
    if build.zip:
        code = b"".join(build.read("classes*.dex"))
        for text, what in ANDROID_CODE:
            if text in code:
                yield f"{what}, in the Kotlin and Java code"
        if not all(TV_UI in app for app in build.read("lib/*/libapp.so")):
            yield (f"the TV interface is missing, or {TV_UI.decode()} has another name "
                   "now: then change it here")
    elif TV_UI in next(build.read("data/app.so" if windows else "lib/libapp.so")):
        yield "the TV interface (lib/tv), only for Android"


def main():
    if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
        sys.exit(__doc__)
    failed = False
    for path in sys.argv[1:]:
        found = list(problems(path))
        failed |= bool(found)
        name = os.path.basename(os.path.normpath(path))
        print(f"{name}: " + ("only what it uses" if not found else ""))
        for line in found:
            print(f"  shouldn't be there: {line}" if "missing" not in line else f"  {line}")
    if failed:
        sys.exit("error: see docs/OPTIMIZATION.md Z3")


if __name__ == "__main__":
    main()
