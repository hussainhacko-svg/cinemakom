#!/usr/bin/env python3
"""Every nativeapi function a Linux release build can call is in its library.

pubspec.yaml builds only some of nativeapi's parts (include_modules), and Dart
looks its functions up when they're first called: one that was left out would
only show as an error at that moment. Run it after updating nativeapi or
window_manager:

  fvm flutter build linux --release
  tool/check_nativeapi.py build/linux/x64/release/bundle
"""
import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    lib = Path(sys.argv[1]) / "lib"
    nm = subprocess.run(
        ["nm", "-D", "--defined-only", lib / "libcnativeapi.so"],
        check=True, capture_output=True, text=True,
    ).stdout
    has = {line.split()[-1] for line in nm.splitlines()}
    # Every function the package declares, and of those the ones the compiled
    # Dart code still names: the ones it can call.
    config = Path(__file__).parent.parent / ".dart_tool/package_config.json"
    root = next(
        p["rootUri"] for p in json.loads(config.read_text())["packages"]
        if p["name"] == "cnativeapi"
    )
    declared = set()
    for file in Path(unquote(urlparse(root).path), "lib").rglob("*.dart"):
        declared |= set(re.findall(r"\bexternal\s[^;(]*?\b(\w+)\(", file.read_text()))
    names = set(re.findall(rb"\w{4,}", (lib / "libapp.so").read_bytes()))
    called = {name for name in declared if name.encode() in names}
    if len(called) < 10:
        print(f"found only {called or 'no functions'} in libapp.so: the check no longer works")
        return 1
    missing = sorted(called - has)
    for name in missing:
        print(f"not in the library: {name}")
    print(f"{len(called)} functions called, {len(missing)} missing")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
