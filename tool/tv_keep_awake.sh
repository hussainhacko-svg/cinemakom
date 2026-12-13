#!/usr/bin/env bash
# Keeps an Android TV awake for unattended test runs (docs/MEMORY.md):
# no screen-off, no sleep, no screensaver, and a watchdog that wakes it and
# reconnects adb if either happens anyway.
#
#   tool/tv_keep_awake.sh on <tv-ip:port>     # save the settings, then set them
#   tool/tv_keep_awake.sh watch <tv-ip:port>  # every 60 s: reconnect, wake (run in the background)
#   tool/tv_keep_awake.sh off <tv-ip:port>    # put the saved settings back
#
# The saved values go in build/tv-awake-<serial>.saved: by the TV's serial,
# because its port changes, and a second "on" would save the values this
# script set as if they were the TV's own (seen 2026-12-12). Lost them
# anyway? `adb shell dumpsys settings` shows each setting's "default:", what
# Android itself set. Wake-up keys never
# reach the app (Android keeps KEYCODE_WAKEUP to itself), and the watchdog
# sends one only when the TV isn't awake, so a test's remote keys are left
# alone.
set -euo pipefail
cmd=${1:?on, watch or off}
dev=${2:?the TV as ip:port}
adb=${ADB:-$(command -v adb || echo ~/Android/Sdk/platform-tools/adb)}
a() { "$adb" -s "$dev" "$@" </dev/null; }
# Only on and off need it; watch must start with the TV unreachable too
saved_file() {
  local serial
  serial=$(a shell getprop ro.serialno | tr -d '\r')
  echo "build/tv-awake-${serial:?no serial from $dev}.saved"
}

# namespace key value-while-testing
settings=(
  "global stay_on_while_plugged_in 7"
  "system screen_off_timeout 2147483647"
  "secure sleep_timeout -1"
  "secure attentive_timeout -1"
  "secure screensaver_enabled 0"
  "secure screensaver_activate_on_sleep 0"
  "secure screensaver_activate_on_dock 0"
)

case $cmd in
  on)
    mkdir -p build
    saved=$(saved_file)
    if [[ ! -f $saved ]]; then
      if [[ $(a shell settings get system screen_off_timeout | tr -d '\r') == 2147483647 ]]; then
        echo "warning: the TV is already kept awake, so its own settings can't be saved from here (see the top of this script)" >&2
      fi
      for s in "${settings[@]}"; do
        read -r ns key _ <<<"$s"
        echo "$ns $key $(a shell settings get "$ns" "$key" | tr -d '\r')"
      done >"$saved"
      echo "saved the TV's settings in $saved"
    fi
    for s in "${settings[@]}"; do
      read -r ns key value <<<"$s"
      a shell settings put "$ns" "$key" "$value"
    done
    a shell svc power stayon true || true
    a shell input keyevent KEYCODE_WAKEUP
    echo "kept awake: $(a shell dumpsys power | grep -o 'mWakefulness=[A-Za-z]*' | head -1)"
    ;;
  watch)
    while true; do
      if ! "$adb" devices | grep -q "^$dev[[:space:]]*device"; then
        echo "$(date +%T) adb lost the TV, reconnecting"
        "$adb" connect "$dev" >/dev/null 2>&1 || true
      fi
      state=$(a shell dumpsys power 2>/dev/null | grep -o 'mWakefulness=[A-Za-z]*' | head -1 || true)
      if [[ -n $state && $state != mWakefulness=Awake ]]; then
        echo "$(date +%T) the TV was $state, waking it"
        a shell input keyevent KEYCODE_WAKEUP || true
      fi
      sleep 60
    done
    ;;
  off)
    saved=$(saved_file)
    [[ -f $saved ]] || { echo "nothing saved in $saved"; exit 1; }
    while read -r ns key value; do
      if [[ $value == null ]]; then
        a shell settings delete "$ns" "$key" >/dev/null
      else
        a shell settings put "$ns" "$key" "$value"
      fi
    done <"$saved"
    rm "$saved"
    echo "the TV's own settings are back"
    ;;
  *) echo "on, watch or off" >&2; exit 2 ;;
esac
