#!/usr/bin/env bash
# Fails if an APK can crash itself on purpose (a build made with
# --dart-define=CRASH_TEST=true, docs/CRASHES.md §7):
#   tool/check_no_crash_test.sh <apk> [apk...]
#
# Looks for the property that starts a crash, which is in Kotlin's half
# (classes*.dex) and Dart's (libapp.so), and in no normal build.
set -euo pipefail

[[ $# -gt 0 ]] || { echo "Usage: $0 <apk> [apk...]" >&2; exit 2; }

failed=0
for apk in "$@"; do
  inside="$(unzip -Z1 "$apk")"
  for part in 'classes.*\.dex' 'lib/.*/libapp\.so'; do
    files="$(grep -E "^$part\$" <<<"$inside")" || {
      echo "error: no $part in $apk, so it can't be checked" >&2
      failed=1
      continue
    }
    while read -r file; do
      # Not grep -q: it would end unzip early, and pipefail would hide a hit.
      if (($(unzip -p "$apk" "$file" | grep -ac 'debug\.cinemakom\.crash') > 0)); then
        echo "error: $file in $apk has the crash test: never publish it" >&2
        failed=1
      fi
    done <<<"$files"
  done
done
((failed)) || echo "No crash test in $# APK(s)"
exit "$failed"
