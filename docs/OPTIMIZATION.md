# Faster, smaller and cleaner: the plan

> **Status (2026-12-28):** a plan, waiting for the owner's go. Nothing is built. Milestones Z0–Z8 are checkboxes: tick each as it's done, with the date and the numbers.

**The goal:** the app starts faster, runs smoother and is easier to work on, and each platform's build holds only what that platform uses. Android 7 is no longer supported: **3.1.1 is its last version** (the owner, 2026-12-28).

**What it isn't:** three separate apps. It stays one codebase; "separate versions" means separate contents. mpv in the Android app was the clearest case and is already gone (2026-12-27: the 64-bit APK went from 41.4 to 28.6 MB, the 32-bit from 38.4 to 26.4 MB, CRASHES.md §8).

## 1. Rules

1. **Measure, change, measure again.** A change stays only if its number gets better, or holds where the aim was cleaner code. Before and after run on the same device, in the same session.
2. **No saving is worth a slower app** (MEMORY.md §2.1).
3. **One change, one commit**, so a regression has one suspect. A refactor never travels with a change in behaviour.
4. **Judge start-up, size and memory on release builds.** Profile builds are for finding the cause, never for the verdict.
5. **Each area's own proof still applies:** PLAYER_PERF.md §4 for video on Linux, DOWNLOADS.md §9 for downloads, CRASHES.md §7 for the start, TV.md §9 for the TV.
6. Never run the tests and an APK build at the same time: both rewrite the plugin registrant.

## 2. What we know today

**Size** (arm64 APK, 29.9 MB, a crash-test build of 2026-12-28; sizes unpacked unless noted):

| Part | Size | Needed on Android? |
|---|---|---|
| `libflutter.so` | 11.35 MB | yes |
| `libapp.so` (our Dart code) | 11.01 MB | yes |
| `classes.dex` | 3.5 MB | yes |
| `libsqlite3.so` | 1.73 MB | yes |
| **`libcnativeapi.so`** | **1.48 MB** | **no: the desktop window library** |
| `libsentry.so` | 0.89 MB | yes |
| fonts | ~0.8 MB zipped | yes |
| media_kit's `hls1.4.10.js` | 0.37 MB (0.11 zipped) | no, nor on any platform |
| `app_icon_256.png` | small | no: Linux's window icon |

The Linux bundle is 36 MB (AppImage 26 MB). It holds the whole TV interface (`lib/tv`, 12,979 lines), because `useTvUi` reads `isTv`, which is only known at run time. Windows: 114 MB zip, 80 MB installer.

**Start-up**, from the process to the first screen: Linux 332 ms, the phone 314–354 ms, the tablet about 395 ms. A TV was never measured, and neither was the time from the first frame until Home shows content, on any device.

**Smoothness:** the phone and desktop are within their frame budgets, but for 1–2% of frames on the phone (Home scrolling, opening a title). The known slow spots:
- **The TV player:** 4K takes 4.7–7.2 s to start and far seeks 3.4–4.8 s, even from a server on the LAN, so it's the device and not the network (PLAYER.md §14).
- **TV genre pages:** close to the 16.7 ms budget (UI p90 about 15 ms).
- **4K on weak Windows PCs:** reported as possible, never reproduced (PACKAGING.md §4).
- **Linux's 60 fps limit** is Flutter's own timer. It needs our own engine build and stays a separate decision (DESKTOP.md §8.11).

## 3. The profiling tools

No single tool replaces Flutter DevTools, because only it understands widgets and Dart code. The others show what it can't.

| Tool | For | State |
|---|---|---|
| [Flutter DevTools](https://docs.flutter.dev/tools/devtools/performance) | slow frames, rebuilds, Dart CPU and memory, app size | comes with our Flutter (2.61) |
| `tool/ui_trace.py` | the same data from a script: slow frames and what ran in them | in the repo |
| **Perfetto** | Android as a whole: start-up, threads, video decoding, dropped frames | on the tablet; the Python package to read traces is missing here |
| simpleperf | native and Java CPU on Android | in the NDK |
| **perf + Hotspot** | native CPU on Linux (engine, mpv, our C++) | **to install:** `sudo pacman -S perf hotspot` |
| heaptrack | native memory on Linux | installed |

The finished app is still judged by the tests we have: `scroll_perf_test`, `tv_perf_test`, `desktop_perf_test`, `player_perf_test`, `memory_test` and `tool/tv_cadence.sh`.

## 4. Milestones

### Z0: Before starting
- **No release first** (the owner, 2026-12-28). What's waiting on `main` goes out together with this work, in the next release.
- [ ] The commit this work starts from is noted here, so a later problem can be placed: before it (what was already on `main`) or after it.
- [ ] AGENTS.md points to this file.

### Z1: The baseline
- [ ] The tools of §3 installed.
- [ ] A script that writes one release build's sizes by part, for the APKs, the AppImage and the Windows folder.
- [ ] Start-up by step on release builds, cold, the median of at least 14 starts. `StartRecord` already writes a time for every step. One is missing: **Home shows content**.
- [ ] The same on the phone, the tablet, the TCL, this PC, the laptop and Windows.
- [ ] The frame-time, memory and player tests once on each device, as the "before" row.
- [ ] A trace of each slow spot, with its cause written here. Z5 and Z6 are adjusted to what it shows.

### Z2: Android 8 and newer
- [ ] `minSdk = 26` in `android/app/build.gradle.kts`, with the template's leftover TODO comments removed.
- [ ] The old launcher icons (`mipmap-*dpi`) dropped through `tool/brand/generate.py`, never by hand, after checking that TV launchers don't use them.
- [ ] The website keeps a link to 3.1.1 for Android 7, and says that newer versions need Android 8. 3.1.1 will still tell those users about new versions, which won't install: it reads only the version number, and an installed app can't be changed.
- [ ] README, release notes, CRASHES.md, DOWNLOADS.md §5.6 and the code comments say Android 8.
- [ ] A start on an Android 8 emulator, and `tool/recovery_test.py` there.
- `WRITE_EXTERNAL_STORAGE` stays: Android 8 and 9 need it. `third_party/background_downloader` keeps its own `minSdk`, to stay close to upstream.
- Expect little speed or size from this. The gain is one Android version less to support and test.

### Z3: Only what each platform needs
**Android**
- [ ] `cnativeapi` left out with the package's own setting in `pubspec.yaml` (`hooks: user_defines: cnativeapi: skip_platforms: [android]`). Only `full_screen.dart` uses it, on desktop.
- [ ] `app_icon_256.png` only on Linux (`platforms:` on the asset).
- [ ] `file_selector` through its Linux and Windows packages, once it's confirmed that Android never opens it.

**Windows and Linux**
- [ ] `isTv` is a constant `false` off Android, so the TV interface is left out unless `CINEMAKOM_TV=true`. Checked by looking for `TvApp` in `libapp.so`.
- [ ] `screen_brightness` through its Android package alone.
- [ ] `volume_controller` and `share_plus` replaced by a few lines of our own Kotlin. Both come as one package for all platforms, so they can't be left out of desktop any other way. Only the phone's gestures and the log's Share button use them.
- [ ] Windows: ANGLE's `zlib.dll` left out, if a trial shows it's never loaded.

**All**
- [ ] A check in the release workflow and `tool/build_all.sh` that fails when one of these comes back, like `tool/check_version_codes.sh`.
- Left alone: `hls1.4.10.js` (0.11 MB zipped: removing it means keeping our own copy of media_kit), and `jni` on desktop (it comes with `path_provider`).

### Z4: Dependencies
- [ ] `mocktail` removed: nothing uses it. Every other direct dependency is used.
- [ ] The packages used in one place (`qr_flutter`, `package_info_plus`, `device_info_plus`, `http`, `file`) looked at one by one, and replaced only where our own code would be smaller and just as safe.
- [ ] Minor updates in small groups, the tests between them.
- Not touched: `background_downloader` (our patches A–AM sit on 9.6.8; the update is a task of its own, `third_party/README.md`), `nativeapi` (follows window_manager) and Flutter itself.

### Z5: Start-up
Every part keeps its `StartRecord` step and stays inside `_attempt`.
- [ ] **Android:** `isTv` and `isLowRamDevice` in one call instead of two.
- [ ] **Android:** settings opened before `runApp`, beside the platform calls. Today a splash app is built first and then replaced.
- [ ] **All:** the app and device details for the log's header read after the first frame. Today the start waits for them, up to 2 s each for them and for the log file.
- [ ] **All:** Home's requests sent as early as possible, not when Home is first built.
- [ ] **Windows and Linux:** mpv loaded after the first frame, and always finished before a video can open. The rule about two copies of libmpv still holds.
- [ ] **TV:** whatever Z1 shows.
- [ ] `tool/start_record_test.py`, `tool/crash_reports_test.py`, `tool/recovery_test.py` and `tool/linux_crash_test.py` pass again.

### Z6: Performance
- [ ] **The TV player:** a smaller start buffer (`bufferForPlaybackMs`) and seeking to the nearest keyframe (`SeekParameters`), each measured with and without in one install, from the local stream, with `tool/tv_cadence.sh`. `video_player_android` 2.13.0 exposes neither, so this needs a patched copy in `third_party/`. Seeking to a keyframe lands a few seconds off: the owner decides after trying it.
- [ ] **The phone's −30 s seek** (about 2 s), with the same settings.
- [ ] **Opening a title** and **TV genre pages**, by what their traces show.
- [ ] **4K on a weak Windows PC**, once there is one to measure on.

### Z7: Refactor
Moves only, in small commits. The same tests pass before and after each, and nothing a user sees changes.
- [ ] `tv_player_screen.dart` (1,252 lines), `player_controller.dart` (1,194), `player_screen.dart` (1,114).
- [ ] `download_actions.dart` (852), `downloads_screen.dart` (779), `details_screen.dart` (757).
- [ ] Code that nothing uses any more, and comments that no longer match the code.
- [ ] **Last:** `downloads_repository.dart` (3,307 lines), split by job (states, retries, the network, the check). Only after the sign-offs still open in DOWNLOADS_TEST_PLAN.md, and with the whole suite of DOWNLOADS.md §9 in 4 ranges and in 1, on every platform.
- The section numbers in DOWNLOADS.md stay: the code cites them.

### Z8: The proof
- [ ] Analyze, every test, and Z1's measurements again, as before and after in one table here.
- [ ] `tool/update_test.py` and `tool/android_smoke.py`: an update from 3.1.1 keeps the library, settings and downloads.
- [ ] The checks that were already waiting for the next release: the TV ones on the TCL, Windows crash reports (CRASHES.md C10, C11), and a trial of the release workflow.
- [ ] The owner's check on the phone, the TV, this PC, the laptop and Windows.

## 5. The owner's decisions

Open, with what happens if nothing else is said:
1. **Home at start-up:** loaded fresh each time, as today. Showing the last saved Home at once would feel faster, but OFFLINE.md's decision 1 ruled out a saved Home for offline, so it isn't assumed here.
2. **The x86_64 APK:** kept, for emulators and Chromebooks.
3. **The downloads refactor:** only the file is split. The download engine isn't touched.

## 6. Risks

| Risk | Plan |
|---|---|
| A refactor breaks something no test covers | Moves only, small commits, the player and downloads also checked by hand |
| A faster start skips a crash record | The four crash test tools run after Z5 |
| A video opened before mpv is ready | Opening waits for it; tested by opening one straight after the start |
| The TV interface can't be tested on Linux any more | `CINEMAKOM_TV=true` keeps it in that build; `tv_screenshots_test` proves it |
| Android 7 users are offered versions they can't install | 3.1.1 stays downloadable, and the website says so (Z2) |
| The next release holds a lot at once: `main`'s waiting changes and all of this | Z0's marked commit, small commits, and a pre-release (`-rc.1`) before the final one |
| The patched video player falls behind upstream | Listed in `third_party/README.md` like the others, and kept only if the gain is clear |
