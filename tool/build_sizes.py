#!/usr/bin/env python3
"""What a release build is made of, part by part (docs/OPTIMIZATION.md Z1).

  tool/build_sizes.py <apk | folder> [more...]    the parts of each, biggest first
  tool/build_sizes.py --against <old> <new>       what changed between two

Give it an APK, the Linux bundle (build/linux/x64/release/bundle) or the
Windows folder. Sizes are in MB (1,000,000 bytes): unpacked, and for an APK
also as they are in the file. Small files are added up by folder.
"""
import argparse
import os
import sys
import zipfile
from collections import defaultdict

SMALL = 100_000


def files(path):
    """(name, unpacked bytes, bytes in the file) of everything in [path]."""
    if os.path.isdir(path):
        for root, _, names in os.walk(path):
            for name in names:
                full = os.path.join(root, name)
                if not os.path.islink(full):
                    size = os.path.getsize(full)
                    yield os.path.relpath(full, path).replace(os.sep, "/"), size, size
    else:
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                yield i.filename, i.file_size, i.compress_size


def parts(path):
    out = defaultdict(lambda: [0, 0])
    for name, raw, packed in files(path):
        if raw < SMALL:
            folder = name.rsplit("/", 1)[0] if "/" in name else ""
            name = f"{'/'.join(folder.split('/')[:3]) or 'top'}/* (small files)"
        out[name][0] += raw
        out[name][1] += packed
    return out


def whole(path):
    return (sum(f[2] for f in files(path)) if os.path.isdir(path)
            else os.path.getsize(path))


def mb(n):
    return f"{n / 1e6:8.2f}"


def show(path):
    print(f"\n{path}: {whole(path) / 1e6:.2f} MB")
    print(f"{'unpacked':>8} {'in file':>8}  part")
    for name, (raw, packed) in sorted(parts(path).items(), key=lambda p: -p[1][0]):
        print(mb(raw), mb(packed), "", name)


def against(old, new):
    a, b = parts(old), parts(new)
    print(f"{whole(old) / 1e6:.2f} -> {whole(new) / 1e6:.2f} MB "
          f"({(whole(new) - whole(old)) / 1e6:+.2f})")
    print(f"{'unpacked':>8} {'in file':>8}  part")
    changes = {n: (b[n][0] - a[n][0], b[n][1] - a[n][1]) for n in {*a, *b}}
    for name, (raw, packed) in sorted(changes.items(), key=lambda c: -abs(c[1][0])):
        if abs(raw) >= 1000:
            what = " (new)" if name not in a or a[name] == [0, 0] else \
                " (gone)" if b[name] == [0, 0] else ""
            print(f"{raw / 1e6:+8.2f} {packed / 1e6:+8.2f}  {name}{what}")


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("builds", nargs="+")
    p.add_argument("--against", action="store_true")
    a = p.parse_args()
    if missing := [b for b in a.builds if not os.path.exists(b)]:
        sys.exit(f"not there: {', '.join(missing)}")
    if a.against:
        if len(a.builds) != 2:
            sys.exit("--against takes the old build and the new one")
        return against(*a.builds)
    for build in a.builds:
        show(build)


main()
