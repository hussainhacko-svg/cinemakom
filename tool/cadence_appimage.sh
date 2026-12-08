#!/usr/bin/env bash
# Plays the cadence clip and records the screen while the video plays alone
# (docs/PLAYER_PERF.md §4). Run it on the machine being measured, in its
# desktop session. One command for all three sides of the comparison:
#
#   tool/cadence_appimage.sh <test AppImage> <out dir> <name> [Hz]    # the layer
#   CINEMAKOM_VIDEO_LAYER=0 tool/cadence_appimage.sh <test AppImage> ...  # the texture
#   tool/cadence_appimage.sh --plain-mpv <clip> <out dir> <name> [Hz]  # plain mpv
#   tool/screen_cadence.py <out dir>/<name>.mp4 --numbered --rate <Hz>
#
# The AppImage modes need the clip served on 127.0.0.1:8765
# (tool/serve_video.py <clip>) and a perf-test AppImage:
#   tool/build_appimage.sh -o <dir> --label cadence --
#   -t integration_test/memory_test.dart --dart-define=MEMORY_SCENARIO=perf
#   --dart-define=MEMORY_STREAM=http://127.0.0.1:8765/clip.mp4
#   --dart-define=PERF_ROUNDS=1
# It prints mpv's counters and Flutter's frame times (the "perf #1" line).
# The app runs unpacked, so nothing is installed.
#
# --plain-mpv plays the clip file itself in the system's mpv
# (--hwdec=auto --start=1200, windowed) and prints the same counters from
# mpv's IPC (the "plain mpv" line).
#
# Records with gpu-screen-recorder (-w screen). On KDE the window is raised
# first with a KWin script (it opens behind the terminal); the output says
# whether it was found.
set -uo pipefail
plain=0
if [[ ${1:-} == --plain-mpv ]]; then plain=1; shift; fi
if (($# < 3)); then
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 2
fi
input=$(readlink -f "$1"); out=$(readlink -f "$2"); name=$3; hz=${4:-60}
mkdir -p "$out"; work=$(mktemp -d); mpv_pid=
cleanup() {
  [[ -n $mpv_pid ]] && kill "$mpv_pid" 2>/dev/null
  ((plain)) || pkill -x cinemakom
  rm -rf "$work"
}
trap cleanup EXIT

# Raises the window that matches a KWin JS condition on `w` (KDE only).
raise_window() {
  [[ ${XDG_CURRENT_DESKTOP:-} == *KDE* ]] && command -v qdbus6 >/dev/null ||
    return 0
  local tag="cadence-raise-$$" since id
  cat > "$work/raise.js" <<EOF
let found = false;
for (const w of workspace.windowList()) {
  if (!w.normalWindow || !($1)) continue;
  w.minimized = false;
  workspace.activeWindow = w;
  print("$tag raised: " + w.caption);
  found = true;
}
if (!found) print("$tag not found");
EOF
  since=$(date '+%Y-%m-%d %H:%M:%S')
  id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript \
    "$work/raise.js" "$tag") || { echo "KDE: couldn't load the KWin script"; return 0; }
  qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null
  sleep 1
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$tag" >/dev/null
  journalctl --user --since "$since" -o cat 2>/dev/null | grep -o "$tag.*" |
    sed "s/^$tag /KDE: window /" | tail -1
}

record() {
  timeout -s INT 22 gpu-screen-recorder -w screen -f "$hz" -fm cfr -k h264 \
    -q ultra -o "$out/$name.mp4" >/dev/null 2>&1
}

if ((plain)); then
  sock="$work/mpv.sock"
  mpv --hwdec=auto --start=1200 --input-ipc-server="$sock" "$input" \
    > "$out/$name.log" 2>&1 &
  mpv_pid=$!
  ipc() {  # ipc <property>: its value, or "n/a"
    printf '{"command":["get_property","%s"]}\n' "$1" |
      socat -t 1 - "UNIX-CONNECT:$sock" 2>/dev/null |
      sed -n 's/.*"data":\([^,}]*\).*/\1/p' | tr -d '"' | head -1 | grep . || echo "n/a"
  }
  for _ in $(seq 1 60); do
    sleep 1; [[ $(ipc vo-configured) == true ]] && break
  done
  sleep 4  # past the start
  raise_window "w.pid == $mpv_pid"
  sleep 1
  record
  echo "plain mpv: dropped $(ipc frame-drop-count)," \
    "decoder-dropped $(ipc decoder-frame-drop-count)," \
    "late $(ipc vo-delayed-frame-count), mistimed $(ipc mistimed-frame-count)," \
    "hwdec $(ipc hwdec-current)"
  exit 0
fi

pkill -x cinemakom; sleep 1
(cd "$work" && "$input" --appimage-extract >/dev/null)
"$work/squashfs-root/AppRun" > "$out/$name.log" 2>&1 &
for _ in $(seq 1 120); do sleep 1; grep -q "VideoOutput.Resize" "$out/$name.log" && break; done
sleep 17  # past the start and the controls fading
raise_window 'String(w.resourceClass).toLowerCase().includes("cinemakom")'
record
for _ in $(seq 1 240); do
  sleep 1; grep -qE "^perf #1|Some tests failed" "$out/$name.log" && break
done
grep -aE "^perf #1|VideoOutput: (H|S)/W|two libmpv|Some tests failed" "$out/$name.log"
