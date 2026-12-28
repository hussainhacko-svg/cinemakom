#!/usr/bin/env bash
# Fails if a build can crash itself on purpose (one made with
# --dart-define=CRASH_TEST=true, docs/CRASHES.md §7):
#   tool/check_no_crash_test.sh <apk | AppImage> [...]
#
# Looks for what starts a crash, which is in the native half (classes*.dex, or
# the AppImage's program) and in Dart's (libapp.so), and in no normal build.
set -euo pipefail

[[ $# -gt 0 ]] || { echo "Usage: $0 <apk | AppImage> [...]" >&2; exit 2; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failed=0
n=0
for file in "$@"; do
  inside="$tmp/$((++n))"
  mkdir "$inside"
  case "$file" in
    *.apk)
      parts=('classes*.dex' 'libapp.so')
      unzip -qo "$file" 'classes*.dex' 'lib/*/libapp.so' -d "$inside" || true ;;
    *.AppImage)
      parts=('cinemakom' 'libapp.so')
      (app="$(realpath "$file")"; cd "$inside"
        for part in cinemakom lib/libapp.so; do
          "$app" --appimage-extract "usr/lib/cinemakom/$part" >/dev/null
        done) || true ;;
    *) echo "error: $file is neither an APK nor an AppImage" >&2; exit 2 ;;
  esac
  for part in "${parts[@]}"; do
    found=0
    while read -r one; do
      found=1
      if grep -aqE 'debug\.cinemakom\.crash|CINEMAKOM_CRASH' "$one"; then
        echo "error: ${one#"$inside/"} in $file has the crash test: never publish it" >&2
        failed=1
      fi
    done < <(find "$inside" -type f -name "$part")
    if ((!found)); then
      echo "error: no $part in $file, so it can't be checked" >&2
      failed=1
    fi
  done
done
((failed)) || echo "No crash test in $# file(s)"
exit "$failed"
