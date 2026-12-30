#!/usr/bin/env bash
# Checks the version codes of a release's APKs, read from the built files:
#   tool/check_version_codes.sh [--published] <apk> [apk...]
#
# Every APK of a release must have the same code, or Android refuses to
# switch from one to another (arm64 to 32-bit) as a downgrade, with "package
# appears to be invalid". And it must be above every code already released
# (3.1.1's x86_64 APK had 4018), or nobody can update without uninstalling,
# which deletes their library. android/app/build.gradle.kts sets the code.
#
# --published also compares with the newest release on GitHub, pre-releases
# included, but not the one being built ($TAG_NAME). The release workflow
# passes it: the code follows the workflow's run number, which starts again at
# 1 if its file is renamed. It needs gh, signed in. Local builds go without:
# they use pubspec.yaml's build number, which is behind the workflow's.
set -euo pipefail

highest_old=4018
published=0
if [[ "${1:-}" == --published ]]; then
  published=1
  shift
fi

[[ $# -gt 0 ]] || { echo "Usage: $0 [--published] <apk> [apk...]" >&2; exit 2; }

sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
aapt2="$(find "$sdk/build-tools" -name aapt2 2>/dev/null | sort -V | tail -1)"
[[ -n "$aapt2" ]] || { echo "No aapt2 in $sdk/build-tools" >&2; exit 2; }

code_of() {
  local badging
  badging="$("$aapt2" dump badging "$1")"
  sed -n "s/^package:.* versionCode='\([0-9]*\)'.*/\1/p" <<<"$badging"
}

if ((published)); then
  # Anything that fails here fails the check: a release must not go out
  # unchecked.
  last="$(gh release list --exclude-drafts --limit 20 --json tagName,publishedAt \
    --jq "[.[] | select(.tagName != \"${TAG_NAME:-}\")] | max_by(.publishedAt) | .tagName // empty")"
  [[ -n "$last" ]] || { echo "error: no release to compare with" >&2; exit 1; }
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  # One is enough: after 3.1.1 a release's APKs share their code.
  gh release download "$last" --dir "$tmp" --pattern '*-android-arm64-v8a.apk'
  old="$(code_of "$tmp"/*.apk)"
  [[ -n "$old" ]] || { echo "error: no version code in $last's APK" >&2; exit 1; }
  echo "$old  $last, published"
  ((old <= highest_old)) || highest_old="$old"
fi

first=""
failed=0
for apk in "$@"; do
  code="$(code_of "$apk")"
  echo "${code:-?}  $(basename "$apk")"
  if [[ -z "$code" ]]; then
    echo "error: no version code in $apk" >&2
    failed=1
    continue
  fi
  first="${first:-$code}"
  if ((code <= highest_old)); then
    echo "error: $code isn't above $highest_old: people couldn't update" >&2
    failed=1
  fi
  if ((code != first)); then
    echo "error: $code differs from $first: every APK needs the same code" >&2
    failed=1
  fi
done
exit "$failed"
