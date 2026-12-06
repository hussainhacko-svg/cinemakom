# Player smoothness on Linux: the plan

How video reaches the screen on Linux desktop, what makes it hitch, how we
measure it exactly, and milestones V0–V5 as checkboxes. Started 2026-12-02.
Phones and TVs use ExoPlayer and aren't part of this (the owner: "on my
phone it's working perfectly fine"). Windows gets its own pass later (V5),
with the same measurement.

Related: docs/PLAYER.md §13 (the findings of 2026-12-02) and §14 (the Linux
render rows), docs/MEMORY.md (memory targets every change here must keep),
`third_party/README.md` (our media_kit_video changes).

## 1. What the owner saw (2026-12-02)

1. After the move to Flutter 3.50.1: "the video player is lagging very hard
   on both machines". **Fixed the same day** (PLAYER.md §13): Flutter 3.50
   leaves no EGL context current on the platform thread, so media_kit_video
   fell back to S/W rendering, every frame drawn on the CPU. Laptop, local
   4K: ~1,780 frames in 55 s instead of ~2,640, seeks 2–3× slower. Our copy
   now finds Flutter's EGL display itself (`video_output.cc`).
2. Then: "it's better but still visible, on the laptop only". **Open**: the
   subject of this plan.

## 2. Why it hitches (what's known)

- **No dropped or late frames.** mpv's counters stay at 0, on The Odyssey's
  live 4K and on test clips, inside the AppImage. The player keeps up.
- **Frames land on the wrong refresh.** A 23.976 fps video on a 60 Hz screen
  should show each frame for 2 or 3 refreshes, in turn. About twice a second
  on the laptop, a frame stays 4 and the next 1 (a visible stutter), in
  clusters. The same on Flutter 3.47.9: not from the upgrade.
- **The cause:** media_kit_video draws the video as a texture inside
  Flutter's frame, and Flutter's Linux embedder presents frames on a 60 Hz
  timer of its own, not tied to the display's refresh (no vsync on Linux).
  A frame due near a refresh boundary sometimes misses it.
- **Laptop only, in practice:** at 60 Hz a missed refresh is 17 ms, which
  shows. This PC's screen (120 Hz now, 200 Hz VRR possible) misses by 8 ms
  or less.
- **Plain mpv is the target.** On the laptop it shows the same clip with no
  hitches at all: its Wayland output schedules each frame for a chosen
  refresh from the compositor's presentation times.

## 3. The owner's decisions

1. **2026-12-02:** fix it rather than accept it; not by reverting Flutter.
2. **2026-12-02:** option 1, mpv's display sync on the texture path, was
   tried and dropped (16 hitches instead of 24 on the laptop, 1 skipped
   frame, mpv mistimed 59; it times frames to Flutter's renders, which
   aren't the display's).
3. **2026-12-02:** option 2, **the video in its own Wayland subsurface**,
   under Flutter's, presented on the compositor's timing. A prototype first
   (done, §6), then finish it.
4. **2026-12-06:** only Wayland is supported on Linux. X11 isn't checked
   or fixed (its video renders on the CPU, PLAYER.md §13).
5. **2026-12-06:** the laptop is measured **on battery, in power-saver**
   (`powerprofilesctl get` says `power-saver`, the charger out): the worst
   case, and how the owner watches. Every target in §4 holds there.

## 4. How we measure (exactly)

The test that catches what the owner sees: a clip whose every frame shows
its own number, played by the app, the screen recorded at the display's
rate, each recorded frame's number read back.

```
tool/cadence_clip.sh build/cadence/numbered4k24.mp4     # once, ~4 min, 38 MB
tool/serve_video.py build/cadence/numbered4k24.mp4      # serves it on :8765
tool/build_appimage.sh -o <dir> --label cadence -- \
  -t integration_test/memory_test.dart --dart-define=MEMORY_SCENARIO=perf \
  --dart-define=MEMORY_STREAM=http://127.0.0.1:8765/clip.mp4 \
  --dart-define=PERF_ROUNDS=1                            # a perf-test AppImage
tool/cadence_appimage.sh <AppImage> <out dir> <name> [Hz]  # plays it, records 22 s
tool/screen_cadence.py <out dir>/<name>.mp4 --numbered --rate <Hz>
```

- **The clip** (`tool/cadence_clip.sh`): 4K, 23.976 fps, 28 minutes (the
  perf test opens at 20:00 and seeks 5 minutes on), each frame 18 bars: a
  white marker at each end around its number in 16 bits (mid grey 0,
  white 1).
- **The recording:** `gpu-screen-recorder -w screen -f <Hz> -fm cfr`, on the
  laptop (Hyprland) and this PC (KDE; installed 2026-12-02). The app's
  window must be in front: on this PC a KWin script raises it (memory note
  "KDE window scripting").
- **The reader** (`tool/screen_cadence.py --numbered`): finds the bars on
  three rows (two must agree, so another window on the same row isn't
  misread), learns the two grey levels from each frame (recorders map them
  differently: 128/235 come out 41/154 on this PC), and reports how many
  refreshes each frame stayed, skipped and out-of-order frames, and the
  **hitches**: frames held any other count than the rate's (2 or 3 at
  60 Hz, 5 at 120 Hz), per minute.
- **mpv's side** comes in the same run: the perf test's `perf #1` line has
  dropped, decoder-dropped, late and mistimed frames, Flutter's raster
  times, stalls, start and seek times.
- **Always against plain mpv** on the same machine and clip
  (`mpv --hwdec=auto --start=1200 <clip>`, recorded the same way).
- The A/B comes from one build: `CINEMAKOM_VIDEO_LAYER=0/1` and
  `CINEMAKOM_VIDEO_LAYER_SYNC=audio` switch at run time.
- **Pitfalls met:** a locally built plugin dropped into an extracted
  AppImage loads a second libmpv and crashes (issue #15, fixed for local
  builds); build the test AppImage in Docker instead. The laptop's test app
  can open on another workspace: check a frame of the recording.

**Targets** (the laptop on battery, power-saver: §3 decision 5): 0 dropped
and 0 skipped frames, and no stalls; hitches no more than plain mpv's on
the same machine and power state (laptop on battery, power-saver: 0 in
21 s, twice, 2026-12-06); Flutter's raster p90 under
the frame budget with the controls up; start, seeks and memory no worse
than today's (docs/MEMORY.md T1–T4).

## 5. The design (option 2)

```
 Flutter's subsurface: controls, seek bar,   ← cleared to transparent
 menus, subtitles (Flutter 3.50 draws a        each frame by Flutter
 Wayland window into one)
 Our subsurface: the video (mpv)             ← placed above the window,
                                               below Flutter's
 The window (GTK), Flutter's background colour
```

- `third_party/media_kit_video/linux/video_layer.cc`: the subsurface on the
  window's `wl_surface` (`place_above` the parent puts it below Flutter's,
  which needs no access to Flutter's internals), desync, an empty input
  region; an EGL window surface on it with mpv's context; a render thread
  that renders, sets alpha opaque (mpv leaves it at 0), swaps with interval
  1 (the swap waits for the compositor's frame callback) and reports the
  swap to mpv.
- The player paints nothing behind the video (`PlayerEngine.videoUnderApp`:
  a transparent `Scaffold`, no texture in the tree). The texture's populate
  never renders mpv while a layer exists (two threads mustn't).

## 6. Results so far (prototype, 2026-12-02)

Numbered clip, ~21 s each.

| Hitches | Texture (today) | Layer, display sync | Layer, audio sync | Plain mpv |
|---|---|---|---|---|
| This PC, 120 Hz | 28 | **4** (mistimed 2) | – | 36 (windowed) |
| Laptop, 60 Hz | 42 (24 in another run) | 20–34 (`4222` bursts, mistimed 53–81) | 20 (single `41`s) | **0** |

- Flutter's controls, seek bar and Arabic subtitles draw over the layer
  (screenshots); `player_perf_test` passes with it.
- Raster p90 0.5–0.9 ms with the layer, 28–30 ms on the texture (Flutter no
  longer waits for mpv's frame time).
- The layer's swaps on the laptop: every 16.67 ms, ~0 early or late. So the
  compositor side is right; the leftover hitches are which refresh mpv's
  frame goes to.

**Flutter 3.50.2 (2026-12-06).** Its Linux fix (PLAYER.md §13) doesn't
change when Flutter presents. The laptop, the same session, the 3.50.1
prototype AppImage and a 3.50.2 one (`cadence-3502`), the numbered clip
(`numbered2.mp4` there):

| Laptop hitches, ~21 s | 3.50.1 | 3.50.2 |
|---|---|---|
| Texture | 22, 27, (110) | 12, 19, (155) |
| Layer, audio sync | 17 | 22, 18, 17 |
| Plain mpv (0.42) | 0, 0 | |

- The laptop was **on battery, power-saver** (the rows above didn't note
  the power state). In brackets, a run where the texture **stalled**: frames
  held 7–8 refreshes (~7.5 shown a second) for a stretch, 208 and 311
  skipped, while mpv still counted 0 dropped and 0 late. One run in three
  on each version, never on the layer (four runs). Battery and
  power-saver is the case to fix (§3 decision 5), so this is a real
  problem.
- 3.50.2 is no worse; the texture may be a little better.

## 7. Milestones

### V0: Measuring tools
- [x] `tool/cadence_clip.sh`, `tool/screen_cadence.py --numbered`, `tool/cadence_appimage.sh`, `MEMORY_VIDEO` for the memory test's title *(2026-12-02)*
- [x] Baselines: the laptop (texture 24–42 hitches, plain mpv 0) and this PC (texture 28, plain mpv 36) *(2026-12-02)*
- [ ] `tool/cadence_appimage.sh` raises the window on KDE by itself, and a `--plain-mpv` mode, so one command measures all three
- [ ] The laptop's runs are on battery, power-saver (§3 decision 5): `tool/cadence_appimage.sh` prints the power state and refuses another unless asked
- [x] Plain mpv again on the laptop on battery, power-saver: 0 hitches, 0 skipped, twice *(2026-12-06)*

### V1: Prototype of the layer
- [x] Subsurface, render thread, transparent player, no texture; off unless `CINEMAKOM_VIDEO_LAYER=1` *(2026-12-02, `1ec24a7`)*
- [x] Measured on both machines (§6) *(2026-12-02)*

### V2: Frame scheduling (next: the laptop to plain mpv's 0)
- [ ] Audio sync without mpv's blocking wait (`BLOCK_FOR_TARGET_TIME=0`): read each frame's target time (`MPV_RENDER_PARAM_NEXT_FRAME_INFO`) and the refresh grid from the swap times, and present each frame on the refresh nearest its target, as mpv's own Wayland output does (repeat the last frame's buffer, or skip the swap, on refreshes without a new one)
- [ ] Try the presentation-time protocol (`wp_presentation`) for exact refresh times, if the swap times aren't enough
- [ ] Measure: laptop and this PC, against plain mpv; also 25, 30, 50 and 60 fps clips (`tool/cadence_clip.sh` with another rate)
- [ ] Choose the sync mode by these numbers, and drop the other

### V3: Finish the layer
- [ ] Resizing and maximising: the subsurface follows the view's size and position without a frame of the wrong size; the video and UI move together, or at worst a frame apart
- [ ] Scale: integer scale (done) and this PC's 125 % (Flutter uses GTK's integer scale 2; check the layer matches it exactly)
- [ ] Full screen in and out
- [ ] Fit modes in mpv instead of Flutter's `Video`: fit (`keepaspect`), fill (`panscan=1`), stretch (`keepaspect=no`)
- [ ] The page transition: the layer shows only while the player is open and its video is ready, and goes the moment the page leaves; nothing left on Home
- [ ] GTK recreates the window's `wl_surface` when the window is hidden and shown: move the layer to the new surface (Flutter does the same, `update_parent_surface`)
- [ ] Quality and episode switches, seeks, pause, speed, subtitles (plain and styled), Up next, the lock, Arabic
- [ ] Fallbacks: no `wl_subcompositor`, or no EGL surface: the texture, as today; logged
- [ ] The screenshots test keeps the texture (Flutter's screenshots can't see the layer)
- [ ] On by default on Wayland; `CINEMAKOM_VIDEO_LAYER=0` keeps the texture

### V4: Check it
- [ ] Every V2 measurement again with the finished build; the player tests, `player_perf_test`, the desktop frame-time test, a memory cycle (docs/MEMORY.md T1, T2)
- [ ] The AppImage on the laptop and this PC; the owner watches a 4K film on each

### V5: Windows (later)
- [ ] The same measurement on the owner's Windows PC (record with ffmpeg's desktop capture, a step in `tool/windows_input.ps1`)
- [ ] If it hitches: the Windows version of the idea (a DirectComposition visual or a child window for the video, under Flutter's)
