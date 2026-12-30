# Cinemakom Player: Build Plan (Phase 4)

**The player is the most important part of the app.** This file is the detailed plan for PLAN.md Phase 4, and it replaces that phase's short list. Read it with `docs/API.md` §3 (streams, subtitles, intro ranges, seek previews) and `docs/DESIGN.md` §8 (the player screen).

---

## 1. What "the best player" means here

These are the targets. Every milestone below is checked against them.

| Area | Target |
|---|---|
| **Start** | The first frame appears within 3 s of tapping Play on 1080p over a normal connection, even though 1080p files aren't fast-start (API.md §3). A `BulbLoader` shows while it loads, never a spinner or a black screen |
| **Seeking** | A seek inside the buffer is instant. A seek outside it shows the loader and plays within 2 s. A jump of up to 60 s lands exactly where it was asked; a longer one may land on the nearest keyframe, a few seconds off, where that's much faster (Android, the owner, 2026-12-28) |
| **Never stuck** | Every failure ends in a clear message with **Try again**. An infinite loader is a bug. Expired URLs (403) and dropped connections recover by themselves at the same position |
| **Never lose progress** | At most 10 s of progress is lost, whatever happens: app killed, crash, unplugged laptop |
| **Smooth controls** | The controls run at 60 fps on a mid-range Android phone while 1080p plays. Position updates repaint only the seek bar and the clock |
| **Switching keeps your place** | Changing quality, subtitles or episode keeps the position (quality), the subtitle and speed choices (episode), and the play/pause state |
| **Works everywhere** | Touch on Android and iOS, keyboard and mouse on Linux and Windows, in English (LTR) and Arabic (RTL) |

## 2. Decisions

*Made 2026-11-19.*
1. **Resume is stored in drift from Phase 4.** The `watch_history` table and its repository are built now (save and read). Phase 5 only adds the Library UI and the metadata refresh.
2. **The seek bar always runs left → right**, in Arabic too. The ±10 s buttons, double-tap zones and the brightness/volume halves follow the same physical direction. Only the top bar's text and chips follow RTL.
3. **Next episode autoplays with a countdown.** An "Up next" card appears near the end, and a 10 s countdown starts the next episode. **Next episode** is always available.
4. **Extras in Phase 4:** subtitle size and delay, seek-bar previews (moved up from Phase 7), and a controls lock on mobile.
5. **Not in Phase 4:** picture-in-picture, casting, background audio, lock-screen media controls (§12).
6. Already decided (PLAN.md §4.1): 2160p is a normal quality, with an always-visible quality chip. "Arabic (styled)" is an extra subtitle choice for ASS tracks. Stream URLs are fetched right before playing and again on a 403. When the API fails, ask the status page once.
7. **Android plays with ExoPlayer, not mpv** (*2026-11-19, after real-phone tests*). media_kit copies each decoded frame back to memory and draws it into a Flutter texture; 4K stuttered visibly on the owner's phone, even after `framedrop=no` cut the dropped frames to 0. `ExoPlayerEngine` (video_player 2.14) decodes in hardware into a Flutter texture with no copy back to memory. *Not* the SurfaceView platform view: Flutter draws that above every widget, so the controls only showed on the letterbox bars. **Confirmed on the owner's phone (2026-11-19): 4K is smooth and the controls work.** **Cost:** no styled (ASS) subtitles on Android; plain tracks are downloaded with the shared headers, parsed in Dart (SRT/VTT) and drawn by the Flutter layer as before. Desktop and iOS keep media_kit. Where the two engines behave differently, this file says so with **Android (ExoPlayer)**; the mpv-on-Android findings in §13 stay for reference.

## 3. What already exists

| Piece | Where | Notes |
|---|---|---|
| Streams, highest first, refetched past the API cache when stale | `MediaRepository.streams` | Add `streams(id, fresh: true)` to always bypass the cache after a 403 (a URL can claim days of validity and still fail) |
| Subtitles, one plain track per language, plus styled ASS | `MediaRepository.subtitles`, `oneTrackPerLanguage` | `MediaDetails.subtitles` also carries them |
| Intro ranges | `MediaDetails.introRanges` (`SkipRange.contains`) | 1–3 ranges |
| Seek previews | `MediaRepository.seekPreview`, `SeekPreview.frameAt` | `null` for 49% of titles |
| Episodes, sorted, with labels | `MediaRepository.episodes`, `Episode.numbering` | Never episode titles |
| Default quality and subtitles | `settingsProvider` (`PreferredQuality.height` = `VideoSource.height`) | |
| Shared headers | `ApiClient.defaultHeaders` | Passed to `Media(httpHeaders:)`. Never copied |
| Status page | `StatusRepository.cinemanaHealth()`, `ErrorView` / `errorMessage` | |
| Packages | media_kit 1.2.6, media_kit_video 2.0.1, media_kit_libs_linux, media_kit_libs_windows_video, media_kit_libs_macos_video and media_kit_libs_ios_video (never `media_kit_libs_video`: it puts mpv in the Android APK too), video_player 2.14 (Android), drift + drift_flutter, wakelock_plus, screen_brightness_android and screen_brightness_ios, window_manager 0.7.2 | `MediaKit.ensureInitialized()` already runs in `main.dart`, on desktop only |
| Where Play plugs in | `details_screen.dart`, `home_hero.dart`, `episode_list.dart` | Wired in M2 through `openPlayer` |

**media_kit facts this plan relies on** (read from the package source):
- `Media(uri, httpHeaders:, start:)`: per-media headers and a start position.
- `SubtitleTrack.uri(url, title:, language:)` loads an external subtitle file.
- `PlayerConfiguration`: `bufferSize` (default 32 MB, which is only about 12 s of 4K), `libass`, `libassAndroidFont` / `libassAndroidFontName` (Android only, set before mpv starts), `title`.
- Its mpv defaults: `cache=yes`, `cache-on-disk=yes`, `hr-seek=yes`, **`network-timeout=5`** (too short for multi-GB files on a slow node), `keep-open=yes`.
- `NativePlayer.setProperty(name, value)` sets any mpv property at runtime.
- The `Video` widget hides its own subtitle text when `libass` is on, but `SubtitleView` is exported, so we can place our own.
- Hardware decoding is on by default (`hwdec: auto`).

## 4. Architecture

```
lib/
  core/
    player/
      player_engine.dart        # PlayerEngine interface: open, play/pause, seek, rate, volume, subtitle, streams of state
      media_kit_engine.dart     # desktop and iOS: the only file that imports media_kit (mpv options, headers, error mapping)
      exo_player_engine.dart    # Android: the only file that imports video_player (texture view, SRT/VTT parsing)
      subtitle_fonts.dart       # copies the bundled Arabic font to disk for libass (desktop and iOS)
    storage/
      database.dart             # drift DB (watch_history now; favorites and downloads later)
  data/
    models/
      playback_request.dart     # what to play: a title, an optional episode, an optional start
      watch_progress.dart       # one row of watch_history, plus isFinished / resumeAt rules
    repositories/
      library_repository.dart   # watch_history: save, read, latest per series (favorites in Phase 5)
  features/player/
    player_screen.dart          # route page: Video + overlay layers, orientation, full screen, the lock, the menus
    player_session.dart         # what this screen and the TV's both do: progress saved in the background, audio focus, wakelock, notes
    player_keys.dart            # the desktop keys (§9.2)
    player_controller.dart      # PlayerController (Riverpod Notifier): the playback session, what the engine reports, the intents
    controller/                 # its other parts: core (shared state), loading, recovery, subtitles, up_next (with Skip intro)
    player_engine_providers.dart # which engine, and reading a subtitle file
    player_state.dart           # immutable PlayerState (source, quality, subtitle, speed, fit, status, error…)
    quality.dart                # pickQuality(): closest to the preference
    subtitles.dart              # subtitle choices and the default pick
    subtitle_direction.dart     # Arabic lines in reading order, whichever way the file has them
    up_next.dart                # next-episode rules and the countdown
    widgets/
      controls_overlay.dart     # scrim, top bar, centre buttons, bottom bar, auto-hide
      seek_bar.dart             # played / buffered / thumb, LTR, scrub with preview
      seek_preview_frame.dart   # one sprite cell, drawn with drawImageRect
      chip_menus.dart           # the menus' sheet (below 600 dp) and popover, and the subtitle menu
      player_menus.dart         # quality, speed, fit, More
      player_notices.dart       # the loader, Resuming from, short notes, the failure, Unlock
      subtitle_layer.dart       # Flutter-drawn plain subtitles (size setting, lifts above the controls)
      skip_intro_button.dart
      up_next_card.dart
      episodes_panel.dart       # series: pick another episode without leaving the player
      gesture_layer.dart        # mobile: taps, double-tap seek, swipes, lock
```

**Rules**
- **Only `media_kit_engine.dart` imports media_kit, and only `exo_player_engine.dart` imports video_player.** Everything else talks to `PlayerEngine`, so the controller is unit-tested with a `FakeEngine` and the screens are widget-tested without native code. Engine differences are flags on the interface (`supportsStyledSubtitles`, `errorsStopPlayback`), never platform checks in the controller.
- **What every engine promises** *(2026-11-24)*: `open()` never throws (a file that can't open is an `errors` event), the latest `open()` wins (an overtaken one closes whatever it made and reports nothing), and once `dispose()` has started every call is a no-op, nothing is reported, and no native player is left behind. Before this, a quality or episode switch while the first file still set up left a second native player playing behind on both engines, and closing the player mid-open threw (`StateError` on ExoPlayer, `"[Player] has been disposed"` on mpv). ExoPlayer re-checks after every await of `open()`; mpv runs its opens one after another and stops a setup the close overtook.
- **`PlayerController` owns the session.** Screens call intents like `togglePlay()`, `seekBy()`, `selectQuality()`, `selectSubtitle()`, `nextEpisode()`. The controller also owns recovery and saving progress.
- **Headers:** the engine receives `ApiClient.defaultHeaders` and passes it to `Media(httpHeaders:)`. Subtitle URLs and sprite sheets get the same headers (sprites through `MediaImage` or the shared header map).
- **Sources are a sealed type:** `RemoteSource(videoId)` now, `LocalSource(filePath, subtitlePath)` in Phase 6, so offline playback reuses the same player.
- **Route:** `/watch/:id` is a **top-level route on the root navigator**, outside the tab shell, so the nav bar is hidden. `openPlayer(context, request)` goes in `navigation.dart`. The `PlaybackRequest` travels as `extra`. A bare `/watch/:id` (deep link, hot restart) rebuilds it from the ID.
- **Performance:** the `Video` texture is never inside an `Opacity`, `ClipRRect` or `saveLayer`. Controls fade with one `FadeTransition` on the overlay only. Position text updates at most 4× a second, and the seek bar is a `RepaintBoundary` driven by a `ValueListenable`. `PlayerState` excludes the position, so menus and chips don't rebuild every tick.

## 5. Engine setup

**Android (ExoPlayer):** `ExoPlayerEngine` uses ExoPlayer's defaults: hardware decoding, its own buffer, and its own retries of a failed read (then it stops with an error, §6). The only settings are the texture view (decision 7) and the shared headers. The table below is mpv only.

**mpv (desktop and iOS)** is set in `media_kit_engine.dart`, once per player. "Mobile" below now means iOS. Those values were measured on Android before decision 7; check them when iOS starts (PLAN.md Phase 6).

| Option | Value | Why |
|---|---|---|
| `bufferSize` | 64 MB mobile, 192 MB desktop | 32 MB holds about 12 s of 4K (22 Mbit/s). Read-ahead must cover several seconds of 4K |
| `ytdl` | `no` | Otherwise mpv runs its youtube-dl hook on every failed URL (seen in M0): a slow, useless subprocess |
| `network-timeout` | `20` | The default 5 s drops slow CDN nodes on the tail read that non-fast-start files need |
| `demuxer-readahead-secs` / `cache-secs` | 20 / 60 (desktop), 20 / 30 (mobile) | Fast seeks near the playhead without filling a phone's memory |
| `cache-on-disk` / `demuxer-cache-dir` | `yes` desktop (`<cache>/mpv-cache`), **`no` mobile** | On Android the disk cache fails ("Failed to create file cache", M0). On Windows it failed with the same error until `demuxer-cache-dir` was set; on Linux it also keeps the cache out of tmpfs `/tmp` |
| `framedrop` | default desktop, **`no` mobile** | On a real phone (CPH2423) 4K dropped 14–20 frames per 25 s that were never late (`vo-delayed-frame-count` 0): a visible stutter. With `no`: 0 dropped, full 23.976 fps. Rendering tweaks (1080p surface, `gpu-dumb-mode`, `opengl-swapinterval=0`, `display-resample`) didn't help; `mediacodec_embed` only halved it. (Measured by `player_4k_test.dart`, removed at M9 with decision 7.) |
| `hwdec` | `auto` (default) | 4K H.264 needs hardware decoding on phones. Fall back to `no` once on decoder errors |
| `libass` | `true` | Needed for the styled ASS track (§7.2) |
| `sub-visibility` | toggled per track at runtime | Plain tracks are drawn by Flutter, styled tracks by libass (§7.2). Works at runtime (M0) |
| `title` | the media title | Window and task-switcher title on desktop |

There are no HTTP reconnect options. On Linux, mpv 0.42 reads over its curl backend, which resumes a cut connection by itself ("retrying from <offset>"). ffmpeg (as measured on Android in M0) does the same ("Will reconnect at …"). The controller's own recovery (§6) covers the rest.

## 6. Playback flow

**Opening a title** (`PlayerController.open(request)`):
1. **In parallel:** `details` (if not passed in), `streams`, `subtitles`, `seekPreview`, the saved progress, and for a series the episode list.
2. **Pick the quality** (§7.1) and the subtitle (§7.2).
3. **Pick the start:** the request's `start`, or the saved position if resume applies (§7.6), or 0.
4. **Open** `Media(url, httpHeaders: defaultHeaders, start:)`, add the subtitle track, set the speed, then play.
5. **While playing:** save progress (§7.6), watch for intro ranges (§7.5) and the end of the episode (§7.7).

**Failure and recovery** (inside the controller):

| What happens | What the player does |
|---|---|
| The stream answers 403, or mpv can't open it | Remember the position, call `streams(id, fresh: true)`, reopen the same quality at that position. Once per minute at most; after that, show the error. **mpv doesn't report the HTTP status reliably** (M0: "Failed to open <url>." on every platform, sometimes "HTTP error 403" in the log), so every open failure is treated as a possibly expired URL |
| An open fails | media_kit sends "Failed to open …" on its error stream, **but `buffering` stays `true` and nothing else changes** (M0). The controller leaves the loading state itself |
| **The file "completes" early** | When a reconnect fails mid-play (for example the URL expired), mpv plays out its buffer and **reports `completed` with no error**: 0:16 of a 2:29:17 film in M0. A completion counts only when the position is within 5 s of the duration. Otherwise it's a stream failure and goes through recovery. Without this rule, autoplay would jump to the next episode |
| The network drops mid-play | mpv reconnects first (M0). If playback is "playing" but the position hasn't moved for 15 s, reopen at the last position with backoff (2, 5, 10 s). Show "Reconnecting…" over the loader. This watchdog also catches a video output that failed silently (M0 on the emulator: `playing=true`, no error, no frames) |
| **Android (ExoPlayer): a stall is not a pause** *(2026-11-24)* | ExoPlayer's `isPlaying` means frames are moving, so it drops at every stall. On a weak connection it flipped many times a second, and the player took each flip as pause/play: the Play/Pause icon flickered, the TV controls kept popping up and taking the focus (from Skip intro), and OK during the stall played instead of pausing, until the buffer recovered or the 15 s watchdog reopened the file (seen once on the TV). The engine now reports `playing` as asked for (play, pause, the end of the file), as mpv does, and a stall only as `buffering`. |
| **Android (ExoPlayer): an error mid-play** | ExoPlayer retries a failed read itself; when it gives up (an expired URL, a long drop) it **stops for good**, paused too, and video_player resets the position and duration to 0. So the engine keeps the last good values (it never sends that 0), reports `errorsStopPlayback`, and the controller recovers at once, at the same position and keeping pause, instead of waiting for the watchdog. ExoPlayer never "completes" early. A failed open stays "buffering", like mpv. *Without this, the film reopened at 0:00 after 15 s, or stayed stuck when paused (fixed 2026-11-19).* |
| The streams or details request fails | `ErrorView` (it asks the status page once, so "Cinemana is having problems" when it's down) with **Try again** |
| No streams at all | "This title isn't available right now", with Back (not Try again, which can't help) |
| Decoder error | mpv falls back to software decoding by itself (`hwdec=auto`), so its errors aren't read. ExoPlayer has no software switch: `PlayerEngine.isDecoderError` spots its renderer errors, and the player moves to the next lower quality at the same place, for the rest of the session, with a note ("This device couldn't play 4K, so it switched to 1080p."). At the lowest quality the usual recovery runs, then the error view. *Built in M9* |
| **One quality keeps failing** *(2026-12-07)* | The CDN answered 503 for one film's 4K file and nothing else (its 1080p played), and the player retried 4K until it showed the error. Now each quality gets `retriesBeforeLowering` (3) recoveries, with fresh URLs, at 0, 2 and 5 s. When the last one fails too, the player opens the next lower quality at once, at the same place, for the rest of the session (the next episode too), with a note ("4K wouldn't load, so it switched to 1080p.", `QualityDrop.stream`). The lower quality starts its own count. At the lowest quality every recovery delay is used, then the error view. It covers a refused open and a file that fails mid-play (an early end or a stall), on both engines. A quality that plays for 30 s after a recovery starts over at 0 attempts, so an occasional failure never lowers it. A downloaded file has one quality: it is only reopened. Measured on this PC on real mpv (`integration_test/quality_fallback_test.dart`, a local server): 4K refused, 1080p playing after 7.8 s (4 tries at 4K); 4K back after two retries, it stays 4K; cut at 0:06, 1080p at 0:12 (the buffer's end) 12.9 s later; all refused, the error after 31 s (4 + 4 + 5 tries). ExoPlayer retries each refused open 3 times itself (0, 1, 2 s) before it reports the error (`PlayerEngine.retriesFailedOpens`), so on Android a quality gets one retry of the player's own (`retriesBeforeLoweringSelfRetrying`, the owner's decision 2026-12-08): still 8 requests for it. On the TCL: 1080p after 8.4 s (it was 21.6 s with 3 retries, 16 requests), the cut 13 s (was 26), all refused 44 s (was 71). The release on the real CDN (By Any Means, whose 4K answered 503): 1080p with the note 26 s after Play |
| **The CDN's front or the file's node refuses it** *(2026-12-10)* | The Gallerist (3162152) at 4K never played: `cdn.shabakaty.com` answered 503 on 3 tries in 10 and sent the other 7 to cndw2, which answered 503 every time, while cndw1 and cndw3–6 served the file (docs/API.md §3, *Node failures*). The official website fails the same way. Every open (the first, each recovery with fresh URLs, a quality or episode switch) now asks `ApiClient.probeStream` for the node that serves the file, as downloads do, and opens that node's URL (same path and query). It waits at most `nodeLookupLimit` (5 s). A 503 from every node means the file is gone: the next lower quality opens at once with the usual note (`QualityDrop.stream`), and at the lowest the usual recovery runs, then the error view. Anything else (offline, a 403, no answer in time, a URL off the CDN, a downloaded file) opens the API's URL as before. The check costs about one round trip, and the engine then skips the front's redirect. Measured on the real CDN: on this PC (mpv), 4K playing 2.5 s after Play, from cndw1 (it was 11 s, ending at 1080p after 4 failed tries); on the phone (ExoPlayer), 4K from the resume point, steady at 24 fps (it was 1080p after 2 refused opens). Engine errors are logged through `ApiClient.scrubForLog`: mpv's name the URL, signature included |
| A subtitle fails to load | Keep playing without it and show a short note: "Subtitles couldn't be loaded" |
| The status page is checked | Only after API calls fail, never for CDN errors |

Every error message goes in the ARB files.

## 7. Features

### 7.1 Quality
- **Default:** `pickQuality(sources, preferred)` takes the exact match, else the nearest **lower** quality, else the lowest one above it. 2160p counts like any other quality.
- **Chip:** always visible in the top bar: "1080p", or "4K" for 2160p (`bulb` badge style, DESIGN.md §5).
- **Menu:** every available quality, highest first, with the current one in `bulb` and a check. 2160p shows "4K · about 10 GB per hour" as its caption.
- **Switching:** reopen the new URL at the current position, keeping pause state, speed and the subtitle (external tracks are re-added after `loadfile`). The old frame stays on screen until the new one arrives.
- The pick in the menu applies to this session (and the next episodes), not to Settings.

### 7.2 Subtitles
- **Default from Settings:** Arabic, English or Off. If the language is missing, use Off (never a switch to the other language) and say so once the video plays *(2026-12-29, the owner)*: "No Arabic subtitles. Available: English", or "This video has no subtitles." (`missingSubtitle`, `PlayerState.missingSubtitle`). Nothing is said about Arabic in an Arabic film, or when Off was picked. A series says it once, and again only after an episode that had the language.
- **Choices:** Off, then one plain track per language (SRT preferred, `oneTrackPerLanguage`), then **"Arabic (styled)"** when an ASS track exists. Plain Arabic stays the default.
- **Android (ExoPlayer):** "Arabic (styled)" isn't offered (`supportsStyledSubtitles` is false). Plain tracks are downloaded with the shared headers (`ApiClient.fetchText`), parsed in Dart (SRT/VTT) and drawn by the same Flutter layer. The delay is applied in Dart, and the size is the Flutter layer's own.
- **How they're drawn on mpv (hybrid):**
  - **Plain tracks:** mpv parses the file, `sub-visibility=no`, and `subtitle_layer.dart` draws the current text from the player's subtitle stream in Flutter. It uses IBM Plex Sans Arabic / IBM Plex Sans (cream text with a dark outline, or in a box: *Background* below). It lifts above the controls when they're shown, stays on screen in Fill mode, and follows the size setting. Each line gets its own `Directionality` from its script (or the menu's Direction).
  - **Styled ASS track:** `sub-visibility=yes`, so libass renders it into the frame with its own styles. The Flutter layer hides.
  - **Font for libass:** the ASS files name fonts the device won't have ("Bahij Nassim", "GE SS Text"). Bundle **IBM Plex Sans Arabic Regular** as the fallback. *M0: with only the Medium file libass rendered nothing, and the Regular file works.* `subtitle_fonts.dart` copies it from the assets to the app support folder at startup and sets `sub-fonts-dir` / `sub-font`. (*Before decision 7, Android needed `libassAndroidFont` / `libassAndroidFontName`, because media_kit's Android controller sets `sub-font-provider=none`.*)
- **Size** (Settings → Playback, and a − / + row in the player's subtitle menu, on TV too): Extra small, Small, Medium (default), Large, Extra large. *Five since 2026-12-28 (the owner); before, Small to Large, which kept their sizes.* Each is about 1.2 times the one before: 0.7 / 0.85 / 1 / 1.2 / 1.45. It applies to plain tracks, and to ASS through `sub-scale`.
  - **Medium is 5% of the picture's height**, on every screen (`SubtitleLayer.fontSizeFor`): the height of a 16:9 picture that fits the window, so a tall window doesn't get text too big for its picture. At least 16 dp × the size. There is no upper limit *(2026-12-28; it stopped at 44 dp, which was 3% of a 1440p monitor and 2% of an unscaled 4K one)*.
- **Background** *(2026-12-29, the owner)*: **Outline** (default) or **Box**, a `night` box at 80% behind the lines, without the outline, for bright scenes and over text that is part of the picture. In Settings → Playback and in the player's menu, on TV too. Plain tracks only: styled ones bring their own look, and the menu hides Background and Position for them.
- **Position** *(2026-12-29, the owner)*: **Low**, **Normal** (default) or **High**, in the same places, plain tracks only (`SubtitleLayer.bottomFor`). Low and Normal are 2% and 6% of the height of a 16:9 picture that fits the window (at least 8 and 32 dp; Normal was 32 dp everywhere, hardly off the edge of a big monitor). High is a fifth of the picture above **the picture's** bottom edge, not the black bar's, which clears two burned-in lines. The controls still lift the lines when they'd cover them. On a phone held sideways they lift only as far as two lines still fit under the play button, High too (`ControlsOverlay.subtitleRoom`): the fixed 120 dp put them against it.
- **Delay:** in the subtitle menu, "Sync" with −0.1 s / +0.1 s steps *(0.5 s until 2026-12-29)* and a reset, shown as "+1.5 s". Held, − and + repeat, and after 2 s go 0.5 s at a time (`SyncHold`; on TV with OK held). **G** and **H** do the same from the keyboard without the menu or the controls (§9.2). On mpv it's `sub-delay` (both renderers); on ExoPlayer the engine shifts the parsed cues. See *Remembered* for how long it's kept.
- **Direction** *(2026-12-28; users saw the full stop at the start of Arabic lines)*: in the subtitle menu, **Auto** (default), **Right to left**, **Left to right**. It's kept for each subtitle language apart (what puts an Arabic file right would spoil an English one).
  - **Why:** about 4 in 10 Arabic files were typed at least partly for players that lay every line out left to right, so a line's full stop comes first in the file (`.في الوقت المناسب`; docs/API.md §3, *Subtitles*). Laid out right to left, it lands at the start of the line.
  - **Auto** (`subtitle_direction.dart`): `writtenDirection` reads the whole file once and lets every line with a mark on one side vote. `inReadingOrder` then puts each line in reading order by moving what stands around its words to the other side, and the layer lays it out right to left as before. Files are mixed, so a line that ends its sentence right is left alone in any file, and one that starts with a full stop is put right in any file; only `...`, dashes, quotes and brackets need the file's answer. Moving the marks beats laying the line out left to right, which would put a long line's full stop on its first row and swap the parts around a Latin word.
  - The controller reads the file itself (`subtitleFileProvider`), because mpv only hands over the line on screen. ExoPlayer's engine shares that request.
  - **The other two** lay every line out that way, exactly as the file has it: the way out when Auto is wrong.
  - **Styled tracks** have the opposite problem: libass lays every line out left to right unless its style's `Encoding` is -1, and most files (32 of 36) were made for that. The rest get `sub-ass-style-overrides=Encoding=-1` (`setStyledSubtitleDirection`). It works on the whole file, so mixed styled files keep their odd lines.
  - Not put right: a line with a mark on both sides (`?لقد كنت مخلص جدا.`, about 1% of the lines in those files).
- **Remembered** *(2026-12-28, the owner)*: what was picked in the menu holds the next time that title plays, over Settings.
  - **By title** (a movie, or a whole series): the track, Off included, and the Direction of each language (`subtitle_choices`). A video without that kind of track follows Settings, and the choice stays for the ones that have it.
  - **By video and track:** the delay (`subtitle_delays`), because how far off a file is says nothing about another. So the next episode starts without a delay, and Arabic and English each have their own.
  - The database has them (`LibraryRepository`, schema 7) and `_recallSubtitles` reads them at every load. `SubtitleOption.key` is how a track is saved: never change what it says. C does nothing while there's nothing to choose from, or Off would be remembered.

### 7.3 Speed
0.5×, 0.75×, 1×, 1.25×, 1.5×, 1.75×, 2× with pitch correction (the default on both mpv and ExoPlayer). The chip shows "1×". It's kept for the session, across episodes.

### 7.4 Fit
**Fit** (whole frame, letterboxed; the default), **Fill** (crop to fill the screen), **Stretch**. The chip cycles through them (icon plus a short toast "Fill"). There's no pinch to fill: the owner removed it (2026-11-22); two fingers do nothing. Done with `PlayerEngine.buildVideo(fit:)` (`Video(fit:)` on mpv, a `FittedBox` on ExoPlayer). Plain subtitles stay on screen in Fill because Flutter draws them.

### 7.5 Skip intro
- While the playhead is inside an intro range (`SkipRange.contains`), show **Skip intro** (outlined pill, at the end side above the seek bar, as in the design). It jumps to the range's `end`.
- The button stays visible even when the controls are hidden, and for 8 s at most per range, then folds into the controls.
- Desktop: **S** skips. On a two-range title (cold open, then intro) each range gets its own button.
- *Built (M6):* `PlayerState.intro` (the range under the playhead) and `introPinned` change only when the playhead enters or leaves a range, so the button costs nothing per tick. A range is pinned once per load: seeking back into it shows the button with the controls only. The Up next card wins if both would show.
- **Skip intros automatically** *(owner, 2026-12-29)*: Settings → Playback, on every platform, off by default (`AppSettings.skipIntros`). Each range is skipped as the playhead enters it, exactly to its `end`, with no button. One where the video would start (at 0:00, or where it resumes) is never loaded: the file opens at its `end`, so it buffers once (`_startPastIntro`; one that ends before 10 s, or a downloaded file's, whose details come after it opens, is skipped once it's open). A jump forward into one goes straight to its `end`: one seek, not two (two took 8 s once on the TCL).
  - Going back into a range plays it, with the button (`_introsKept`): the user wants to see it. Playing up to it from before its start skips it again, and so do Start over and a replay.
  - A range that ends within 5 s of the file's end is only offered: skipping it would end the episode.
  - It isn't the user's jump: it goes through `_seekTo`, not `seek`, which counts as someone being there, and "Still watching?" would never come.
  - Quick double taps forward that reach an intro go on from its end, so they land further than the taps add up to (seen on the phone, left as it is).
  - *Checked 2026-12-29 on release builds with Friends and the activity log:* the TCL, the owner's phone (also a downloaded episode: skipped 0.5 s after it opened) and tablet; on Linux by `integration_test/player_test.dart`. *Left:* Windows.

### 7.6 Resume and history (drift)
- **A watched video opened again** stays watched until 30 s into the new viewing (WATCHED.md §3).
- **Table `watch_history`:**
  - `videoId` (primary key: the movie or episode ID)
  - `seriesId` (null for movies), `season`, `episode`
  - `positionMs`, `durationMs`, `finished`, `updatedAt`
  - display metadata: `titleEn`, `titleAr`, `posterUrl`, `kind`
  - Never stream URLs.
- **Saving:** every 10 s while playing, plus on pause, after a seek, on episode change, on leaving the player, and when the app goes to the background (`AppLifecycleListener`). Writes are cheap upserts.
- **Finished:** 95% watched, or less than 2 min left once past the halfway mark (a video under 4 min would otherwise be finished from its start; *2026-11-24*). A finished episode resumes the series at the next one.
- **Resume:** offered when ≥ 30 s were watched and the video isn't finished. The player starts there directly and shows "Resuming from 14:32 · Start over" for 5 s.
- **Details:** the primary button becomes "Resume · S2 E5 · 14 min left" (DESIGN.md §8), and episode rows show progress and watched numerals (DESIGN.md §5).
- **Home's Continue watching row** reads the same table: the newest movie or episode of each title. Unfinished ones resume; a finished episode shows its next one as "Up next" (Phase 5, `continueEntriesProvider`, shared with the Library tab). A card plays straight away, and the player resumes by itself.
- *Built (M4):* `lib/core/storage/database.dart` (drift, `drift_flutter`), `LibraryRepository` (`DriftLibraryRepository`; `MemoryLibraryRepository` for tests, because drift's timers don't mix with widget tests). The screen saves on leaving and on `AppLifecycleListener` hide/inactive (a provider can't save from its own dispose).

### 7.7 Next episode and Up next
- **Next** = the next entry in the sorted episode list, across seasons. Double episodes are one entry. Nothing after the last episode.
- **Next episode** button at the end of the bottom bar (design). Desktop: **N**.
- **Up next card:** it appears at the "finished" point (less than 2 min left or 95%), in the bottom end corner. It shows the season image, "Up next · Season 2 · Episode 6", **Play now** and **Hide**. In the **last 10 s** a countdown ring fills, then the next episode starts. If the file ends sooner (a short credits roll), the countdown starts at the end.
- **Still watching?** After 3 automatic episodes in a row with no input, pause and ask "Still watching?" instead of continuing (saves data overnight, especially in 4K).
- **Episodes panel** (series only): an "Episodes" button next to Next episode opens a side panel (bottom sheet on phones) with the season chips and episode rows from Details. It opens scrolled to the episode playing, in the middle, unless that one is already in view *(2026-12-29, the owner)*. Picking one switches in place and keeps quality, subtitle choice and speed.
- *Built (M5):* the rules are in `up_next.dart` and `PlayerController` (`PlayerState.upNext`: none, card, countdown, stillWatching), drawn by `up_next_card.dart`. The controller's 10 s timer starts the next episode; the ring is only a picture. Choices made while building:
  - **Pause** stops the countdown and keeps the card. Playing again in the last 10 s starts a full countdown.
  - **Hide** also cancels autoplay for that episode. Next episode stays available. A seek back before the finished point hides the card, and it comes back when the playhead returns (unless hidden).
  - **"Still watching?"** is the same card, paused, with Play now and Hide (no extra dialog). "Input" is any tap, key, mouse move or choice in the player (`noteActivity`), so hovering a desktop window counts.
  - **Without Cinemana** (docs/OFFLINE.md §4.7, *2026-12-13*): the next episode is the next *downloaded* one. The true next (same season, the next number) counts down as always. A later one is only offered (`UpNext.offer`, `skipsToNext`): the card and the button say "Next downloaded", nothing counts down, and it waits for a press after the end.
  - The **Episodes panel** reuses Details' `EpisodeList` (it marks the current episode) as a side sheet from the end edge from 600 dp, so landscape phones get the side panel too, and a bottom sheet below 600 dp. A picked episode plays even if the player was paused.

### 7.8 Seek-bar previews
- When dragging the thumb or hovering the bar (desktop), show the frame from `SeekPreview.frameAt` above the thumb (radius 6, with the time under it). It's 90 dp tall on a phone and grows with the window to 150 dp on a big monitor (9% of the width), and it takes **the video's shape** (`PlayerEngine.aspectRatio`), not the sprite cell's: the server squeezes every frame into a 16:9 cell, so a 1.9:1 film looks squashed if drawn at 16:9 (seen on Avengers: Endgame). The source frames are only 120×68 with 256 colours, so they're drawn with `FilterQuality.high` (soft, not blocky). *Checked 2026-11-19:* the website uses the same sheets at 120×68 CSS px, time over the picture, squashed; there's no sharper source. The owner chose this size over a smaller, sharper one. No frame (title without sprites, broken sheet, past the last sheet) = the time alone.
- Sheets load through the shared headers and the image cache. Prefetch the sheet under the playhead and the next one when the player opens. The frame is drawn with `drawImageRect`, not by cropping a widget.
- *Built (M6):* `seek_preview_frame.dart` (`seekSheetImage` is the one provider for both the prefetch and the frame, so the frame comes from the cache). Sheets are decoded at full size (1200 px), because the cells are in source pixels. The bubble stays inside the bar's width. *Bug found while building:* wrapping the bar in a `Stack` only while dragging rebuilt its gesture detector and dropped the drag, so the bar is always inside the `Stack`. *Found on the phone:* a finger on the thumb hid the bubble (the time alone is only 24 dp tall), so a touch drag lifts it 28 dp higher (56 dp was too far); mouse hover keeps it next to the bar.

### 7.9 Buffering and loading
- Opening and seeking outside the buffer: `BulbLoader` in the centre, controls still usable.
- Buffering mid-play: the loader replaces the play/pause icon inside the `bulb` circle after 300 ms (no flicker on short stalls).
- The seek bar shows the buffered range in `velvetStrong` (design).

## 8. Controls (from the design mock)

**Layout** (landscape, controls over a 60% `night` scrim):
- **Top bar:**
  - Start side: back, then the title (`title` style) and "Season 2 · Episode 5" (`caption`, `dust`).
  - End side: outlined chips for **subtitles** ("Arabic"), **quality** ("1080p" / "4K"), **speed** ("1×"), and **fit**.
  - Desktop adds a **fullscreen** button. Mobile adds the **lock** button.
- **Centre:** back 10 s, the `bulb` play/pause circle, forward 10 s.
- **Bottom:**
  - Above the bar, at the end side: **Skip intro** or the Up next card.
  - Then elapsed time, the seek bar (`bulb` played, `velvetStrong` buffered, `velvet` track), and the remaining time ("−28:18").
  - Last: **Episodes** (series) and **Next episode**.
- **Portrait on phones:** the player forces landscape, so there's no portrait layout. Tablets and desktop windows use the same layout at any size. Below about 480 dp wide, the chips collapse into one "⋯" menu.

**Visibility:**
- Controls show on tap, mouse move or a key press, and hide after 3 s of no input while playing.
- They stay visible while paused, while a menu is open, while scrubbing and during errors.
- A tap on the video hides them, paused too. A tap outside an open menu (or back, or a swipe down on the sheet) closes the menu and hides them; picking something keeps them up.
- **Skip intro** and the Up next card stay visible when the controls hide.

**Menus:** each chip opens a bottom sheet below 600 dp and an anchored popover from 600 dp (like `showChoicePicker`). One row per choice, with the current one in `bulb` and a check. Playback continues while a menu is open.

**RTL:**
- The seek bar, the times on either side of it, the ±10 s buttons and the gesture zones keep their **physical** positions (decision 2).
- Times use Western digits (DESIGN.md §2).
- The top bar, the chip order, the menus, Skip intro, the Up next card and the Episodes panel follow `start`/`end`.

## 9. Platform specifics

### 9.1 Mobile (Android, iOS)
- **On enter:** landscape only, immersive mode (`SystemUiMode.immersiveSticky`), wakelock while playing. **On exit:** restore the browsing orientation (auto-rotate by default, or portrait if locked in Settings: `setBrowseOrientation`), system UI, wakelock and brightness.
- **Gestures** (`gesture_layer.dart`, physical sides):

| Gesture | Action |
|---|---|
| Tap | Show or hide the controls |
| Double-tap left / right third | Back / forward 10 s, or what Settings → Double-tap to skip says (5, 10, 15, 20, 30 or 60 s; *2026-12-28*). The ±10 s buttons don't follow it. Repeated taps add up ("+30 s") with a ripple on that side |
| Vertical drag, left half | Brightness (app-level, through `screen_brightness_android`, restored on exit) |
| Vertical drag, right half | Volume (system volume through `lib/core/platform/device_controls.dart`, without the system slider; read as the finger lands) |

  - Drags start 24 dp from the screen edges, so the system back gesture and notification shade still work.
  - The brightness and volume levels show as a slim vertical bar (`bulb` on `velvet`) with an icon.
- **Controls lock:** a lock button in the top bar. While locked, touches are ignored except a small unlock button that appears on tap and hides after 3 s.
- **Audio interruptions:** pause on headphone unplug, incoming calls and other apps taking audio focus. iOS plays sound even with the silent switch on. This needs **`audio_session`** (new dependency): it is the standard package for this and doesn't add background playback.
  - *Built (M7):* `lib/core/player/audio_focus.dart` is the only file that imports it. **audio_session owns audio focus on every platform, and ExoPlayer is told not to take focus itself** (`VideoPlayerOptions(mixWithOthers: true)`): two focus requests from one app take focus from each other (ExoPlayer would pause itself), and audio_session only reports unplugged headphones while it holds focus. A short interruption (a call) resumes afterwards; another app taking the sound for good doesn't; a notification "duck" doesn't pause.
- **Back:** the system back button or gesture leaves the player (saving progress), or unlocks first when locked, or closes an open menu first.
- *Built (M7):* `gesture_layer.dart` (the only place that touches brightness and volume). Choices made while building:
  - A single tap on a side third waits 250 ms for a second tap before toggling the controls; the middle third toggles at once. After a double tap, more taps on that side within 0.7 s keep adding the same step.
  - **No swipe-to-seek** (*owner's decision, 2026-11-19*): a sideways swipe over the video does nothing; seek with the bar, double taps or ±10 s. Swipes are measured from where the finger came down: a scale gesture only starts past its slop (about 36 dp later), which was too late for the 24 dp edge check.
  - The seek bar still wins its own drags, and the buttons their taps.
  - The lock hides Skip intro, Up next and "Resuming from", and unlocks by itself for errors, the end and "Still watching?".

### 9.2 Desktop (Linux, Windows)
- **Mouse:**
  - Moving shows the controls. The cursor hides with them after 3 s.
  - Click on the video = play/pause. Double-click = fullscreen. Scroll wheel = volume.
  - Hover states on every control. Hovering the seek bar shows the preview and time.
- **Fullscreen** through `window_manager` (enter, exit, and restore the previous size).
- **Volume** is mpv's volume (0–100), saved in preferences.
- **Keyboard** (`Shortcuts`/`Actions`, the same keys in both languages):

| Key | Action |
|---|---|
| Space, K | Play / pause |
| ← / → | −10 s / +10 s, or what Settings → Arrow keys skip says (the double tap's setting, §9.1; *2026-12-28*) |
| Shift + ← / → | −60 s / +60 s |
| ↑ / ↓ | Volume ±5 |
| M | Mute |
| F, double-click | Fullscreen |
| Esc | Leave fullscreen, else close a menu, else leave the player |
| S | Skip intro |
| N | Next episode |
| C | Next subtitle choice |
| G / H | Subtitles 0.1 s earlier / later, as in VLC; held, they repeat. The controls stay hidden, so the picture can be watched while timing |
| [ / ] | Slower / faster |
| 0–9 | Jump to 0–90% |

- Every control is reachable with Tab and has a 2 px `bulb` focus ring (DESIGN.md §5).
- *Built (M8):*
  - **Full screen** goes through `lib/core/platform/full_screen.dart` (window_manager 0.7's native `WindowManager.instance.getCurrent()`, the only file that imports it; tests override `fullScreenProvider`). Checked on the Linux window: it fills the monitor and gives the previous size back. Leaving the player restores the window as it was when the player opened.
  - **Click** plays or pauses at once; a **double click** is two clicks (so playback ends up as it was) plus full screen, as on YouTube. A real double-tap recognizer would hold every button's tap for 300 ms.
  - **Volume** (keys, wheel, M) shows a short note ("95%", "Muted") and is saved as `playerVolume`. From mute, ↑ or the wheel starts at 0.
  - **Esc** leaves full screen first, then the player. Menus close themselves on Esc (they are routes).
  - The focus ring is `withFocusRing` (`controls_overlay.dart`), over each button's own border.
  - **Windows: checked (2026-12-02)**, the owner's PC (Windows 11 25H2, the installed release `2.0.0 (2)`), Friends S2E1, with real mouse and keys (`tool/windows_input.ps1`) and each result read in the app's activity log, the window's size or a screenshot: Space and K pause and play; ← / → seek −10 / +10 s and Shift ±60 s; ↑ / ↓ and the wheel set the volume (the note shows, `playerVolume` is saved); M mutes and unmutes; F and a double click on the video fill the monitor (2560 × 1440) and Esc gives the maximised window back; S skips the intro (0:24 → 0:47); N plays the next episode (S2E2); C goes Arabic → English → off; `]` and `[` step the speed 1 → 1.25 → 1.5 and back; 5 jumps to 50 % (11:06 of 22:13) and 0 to the start; a click pauses and plays; the pointer hides after 3 s still and comes back on a move; Tab rings the back button; Esc leaves the player. mpv decoded with d3d11va. The window was on a monitor at 125 %.

## 10. Milestones

Each milestone ends with something that runs, and is checked on **Android and Linux**. Windows is checked from M8 on (needs a Windows machine or VM).

| # | Milestone | Done when |
|---|---|---|
| **M0** ✅ | **Spike** (`integration_test/player_spike_test.dart`, removed at M9 ✅; results in §13): play a 1080p non-fast-start movie, a 4K movie and an anime episode with headers; measure start time; hybrid subtitles (Flutter-drawn SRT plus libass ASS with the bundled font, on Android and Linux); `sub-fonts-dir` at runtime on desktop; how a 403 and a network drop look on the error/log streams; quality switch at a position; 4K on the emulator and on a real phone | The numbers and findings are written into §5 and §13 of this file, and any choice they overturn is changed here first |
| **M1** ✅ | `PlayerEngine`, `MediaKitEngine`, `PlayerController` and `PlayerState`, no UI. `pickQuality`, subtitle choice, recovery (403 → `streams(fresh: true)`), `streams(fresh:)` in `MediaRepository` | Unit tests with `FakeEngine` cover open, quality pick, subtitle pick, 403 recovery, network-drop recovery and errors |
| **M2** ✅ | `/watch/:id` route, `openPlayer`, the player screen with the basic controls (back, play/pause, ±10 s, seek bar, times, buffering loader, auto-hide). Play wired from Details, the hero and episode rows | A movie and an episode play from the app, on Android and Linux |
| **M3** ✅ | Chip menus: subtitles (with size and delay), quality, speed, fit. Settings → Subtitle size | Every switch keeps the position and the other choices |
| **M4** ✅ | drift `database.dart`, `watch_history`, `LibraryRepository`, saving and resume, Details' Resume button, episode progress in the rows, Home's Continue watching row | Force-stop mid-episode, relaunch, and resume within 10 s of where it stopped |
| **M5** ✅ | Series: Next episode, the Up next card and countdown, "Still watching?", the Episodes panel | A full season plays through by itself, and switching episodes keeps the choices. *Checked on the owner's phone 2026-11-19* |
| **M6** ✅ | Skip intro and seek-bar previews | Both work on a title that has them, and nothing shows on one that doesn't. *Checked on the owner's phone and on Linux (live API) 2026-11-19* |
| **M7** ✅ | Mobile: orientation (done early, 2026-11-19: `setPlayerOrientation` and restoring the browsing choice, see AGENTS.md), immersive mode, wakelock, gestures, the lock, `audio_session` interruptions | Checked by hand on a real Android phone (the emulator shows no video), including the ExoPlayer failure checks in §13. *Checked on the owner's phone 2026-11-19* |
| **M8** ✅ (Linux) | Desktop: shortcuts, mouse, cursor hiding, fullscreen, saved volume. First Windows run | Every shortcut in §9.2 works on Linux and Windows. *Linux ✅ (owner, 2026-11-19); Windows ✅ (2026-12-02, §9.2)* |
| **M9** ✅ | Hardening: profile mode on a mid-range phone (60 fps controls, memory with 4K), Arabic/RTL pass, every error state, the integration test | Every target in §1 is met, and PLAN.md §4.1 Player is ticked. *Done 2026-11-19: results in §15. Windows (2026-12-02): §9.2's keys and mouse, memory with 4K (MEMORY.md M3), and the integration tests pass there* |

## 11. Testing
- **Unit:**
  - `pickQuality` (exact, lower, higher, 4K, missing 1080p).
  - Subtitle choice (missing language, styled only).
  - `isFinished` / resume rules.
  - Next-episode order (gaps, double episodes, season boundaries).
  - The Up next countdown and "Still watching?" (with `fake_async`).
  - Recovery paths, with `FakeEngine`, for both engine kinds (`FakeEngine(errorsStopPlayback: true)` acts like ExoPlayer).
- **Repository:** `LibraryRepository` on an in-memory drift database. `streams(fresh: true)` on the fake API client.
- **Widget** (`pumpApp`, `fixtureApi`, `FakeEngine` instead of media_kit):
  - Controls show and hide.
  - Chips and menus.
  - Skip intro inside and outside a range.
  - The Up next card.
  - The seek bar staying LTR in Arabic.
  - Keyboard shortcuts.
  - The locked state.
  - Error states.
- **Engines** *(2026-11-24)*: `test/core/player/exo_player_engine_test.dart` drives `ExoPlayerEngine` through a fake video_player platform (`fake_video_platform.dart`, which can hold initialize, the volume call and dispose so a test can land at any await): what it asks ExoPlayer for, its events and errors, the races above, subtitle timing and 600 seeded broken SubRip/WebVTT files. `integration_test/media_kit_engine_test.dart` does the same for mpv on the real libmpv with two clips ffmpeg makes (offline, about 90 s, needs `ffmpeg`), sweeping each race over 12 delays in both modes (one player, a player per file) and counting live native players (`MediaKitEngine.livePlayers`). media_kit's `open()` waits on the frame loop, so these are `testWidgets` with live frames; media_kit's libmpv doesn't play `av://lavfi:` sources.
- **Integration** (`integration_test/player_test.dart`, live API, Linux and the Android emulator): launch → open a movie → play 5 s → seek → change quality → leave → resume. Then the same for an episode, with Next episode.
- **Manual before release:** a 2-hour movie in 4K on desktop, a full anime season on a phone (plain subtitles; styled on desktop), airplane mode mid-play, and a 403 forced by editing a URL's signature in a debug build, on Linux and on the Android phone.

## 12. Not in this phase
- **Picture-in-picture:** not chosen for now. Android could add it later with a small native change (ExoPlayer makes it easier than mpv did). iOS PiP isn't possible with media_kit's mpv backend.
- **Casting, background audio, lock-screen controls:** later, if wanted. `audio_session` is a first step toward them.
- **Audio track switching:** every file has one audio track (API.md §3).
- **Offline playback (built in Phase 6, 2026-11-19):** `PlayerController._load` asks `DownloadsRepository.playable` first. A finished download plays `file://…` with its saved subtitles and no stream request; ExoPlayer opens it with `VideoPlayerController.file`, and its subtitle loader reads `file:` URLs from disk. The file opens at once; details, previews and episodes fill in as they come (`_fillIn`, since 2026-12-13), and again when Cinemana is back. Without Cinemana, Next episode uses the downloaded episodes (§7.7). Recovery reopens the file instead of fetching URLs. Checked live on Linux (`integration_test/downloads_test.dart`).
- **Long-press for 2× speed:** an idea for later.

## 13. M0 results (2026-11-19)

Measured with the `mpv` 0.42 command line (the same libmpv media_kit uses on Linux) and `integration_test/player_spike_test.dart` on Linux and the Android emulator. A local proxy cut connections and answered 403 on cue.

| Check | Linux | Android emulator |
|---|---|---|
| Start, 1080p (not fast-start), 4K, 720p, from 0 and from 1 h | First frame 0.6–0.9 s, playing 1.1–1.5 s | Playing 3.3–5.5 s, **but no picture** (below) |
| Seek outside the buffer (1080p, to 30 and 120 min) | 0.7–1.0 s | n/a |
| Quality switch 720p → 1080p at 10:02 | 0.7 s, same position, still playing | n/a |
| Plain SRT with `sub-visibility=no` | Text arrives on `player.stream.subtitle`, nothing burned in | n/a |
| Styled ASS with `sub-visibility=yes` | Rendered by libass. `sub-text` is **also** sent, so the Flutter layer hides by state | n/a |
| `sub-delay`, `sub-scale`, `sub-fonts-dir` at runtime | All work | n/a |
| Cut mid-play, then reconnect | Resumed by mpv | ffmpeg "Will reconnect" |
| Cut mid-play, then 403 | `completed=true` at 0:16 of 2:29:17, no error | n/a |
| 403 at open | Error "Failed to open …", `buffering` stuck `true` | n/a |

**CDN:** node `cndw2` accepts expired and forged signatures; `cndw1`, `3`–`6` answer 403. `cdn.shabakaty.com` picks the node, so expiry shows up only sometimes.

**Android emulator:** video never renders, with `vo=gpu` (mpv: "Could not create EGL context for GLES 2.x") or `vo=mediacodec_embed`, with Impeller on or off, even though decoding and the clock run. On the same `Player`, every `open()` after the first also failed to bring the video output back, while a new `Player` per file played. The emulator can't be used for video.
*(2026-12-29: that was mpv. ExoPlayer does show its picture on the Android 11 emulator, on Skia and on Impeller. It's good for checking that a path works, not for judging smoothness or a real driver.)*

**Sound and subtitles but no picture on a cheap TV box** *(reported 2026-12-29: X88 Pro 13, Rockchip RK3528, Mali-450, Android 13, 2 GB, Cinemakom 3.1.1 with the TV interface; other video apps are fine there)*. The Mali-400 and 450 stop at OpenGL ES 2.0. Two things in our path can fail on such a driver without an error the player sees:
- **Impeller.** 3.1.1 drew TVs with it by mistake (TV.md §9). On an emulator that reports ES 2.0 (`-feature -GLESDynamicVersion`) it couldn't link some of its shaders (`GL_MAX_FRAGMENT_UNIFORM_VECTORS`), though video still showed there.
- **Frames as hardware buffers.** From Android 10 on, Flutter takes video through an `ImageReader` and imports each frame into OpenGL (`FlutterRenderer.createSurfaceProducer`). It already avoids that on old Huaweis.

So a chip that stops at ES 2 (`Graphics.kt`) now gets Skia, also in a box that doesn't say it's a TV, and video through a `SurfaceTexture`. The emulator at ES 2.0 plays a film that way, with no Flutter errors. The activity log names the OpenGL version. **Not proven on the box:** no device here has such a chip, so it waits for the user's word.

**Real phone with mpv (answered 2026-11-19, then replaced by decision 7):** video rendered, but 4K stuttered (§5 `framedrop`). Since 2026-12-27 the Android APK has no mpv at all: it was loaded at every start and never played (CRASHES.md §8). `recreatePerFile`, a new `Player` per file, was for Android; only the tests ask for it now.

**Real-phone checks for ExoPlayer** (owner's device, release APK). Done: 4K is smooth and the controls draw over the video. The list below is from M2–M7:
1. Airplane mode for a few seconds mid-play: ExoPlayer resumes by itself, or the player shows "Reconnecting…" and comes back at the same position.
2. ✅ Airplane mode for a minute, while playing and while paused: the player recovers at the same position (paused stays paused), never at 0:00. *Confirmed on the owner's phone 2026-11-19, after the `errorsStopPlayback` fix (§6).*
3. An expired or forged URL signature (debug build): the player fetches fresh URLs and plays.
4. ✅ A quality switch and an episode switch keep the picture. *Checked by the owner with M3 and M5.*

**A file opening at a later point reports 0:00 first (2026-11-26).** On a quality switch, a resume or a recovery, mpv reports position 0 until the new file has loaded and sought (seen in the owner's Activity log on the laptop: "playing @ 0:00" for 2–3 s after picking 4K at 1:48:06, then a pause pressed by hand), and the clock and seek bar showed the video as restarted. `PlayerController` now skips positions under 2 s while a file opens at 10 s or later (`_landing`); a seek ends it, and from 2 s on positions count, so a stream that really starts from the beginning still shows it. Unit tests, and `player_test.dart` checks the clock never drops back during the switch or the resume on the real mpv (it failed at 44:57 → 0 before the fix).

**The old stream plays on while a quality switch opens the new one (2026-12-02).** On Flutter 3.50.1 one of its positions, past the switch point, always arrived after `selectQuality`: it ended the landing guard above and marked the player ready, so the new file's 0:00 then showed as the clock (`integration_test/player_test.dart` was 44:57 off). A quality switch now sets `_switching` as loading a title does, so the controller ignores positions and buffering until `engine.open` returns. `FakeEngine.holdOpen` reproduces it.

**Flutter 3.50 sent Linux video to S/W rendering (2026-12-02, the owner: "the video player is lagging very hard on both machines").** media_kit_video's `video_output_new` (on the platform thread) took Flutter's EGL display and config from the context current there. Flutter 3.50's Linux embedder leaves none current (its Wayland subsurface renderer clears it), so it logged "EGL display or context is invalid" and fell back to S/W rendering: mpv drew every frame on the CPU (`nvdec-copy` on this PC). On the laptop's local 4K: 1750–1810 frames in 55 s instead of ~2640, seeks 2–3× slower, while mpv's dropped and late counters stayed 0 (the frames came late to the screen, not to mpv). Our copy (`third_party/README.md`) now gets the display the way the embedder does (`eglGetPlatformDisplayEXT`) when none is current. Laptop, same test: 0 dropped, 0 late, 2642–2649 frames, start 558–562 ms, seeks 104–366 ms (3.47.9: 2637–2641, 547–551, 105–467). Inside the AppImage, with its own mpv (`vaapi-copy`): 3079–3087 frames, start 900–910 ms, seeks 374–1200 ms (3.47.9's AppImage: 3049–3063, 910–928, 419–835). Six 4K open/play/close cycles there stay at 314–331 MB after each close: a closed video's texture, which `texture_gl.cc` used to delete where no context is current now, is deleted on the raster thread. **After a Flutter upgrade, the log must say "H/W rendering", never "S/W rendering".**

**Flutter 3.50's Linux engine crashes libmpv's LuaJIT (2026-12-02).** `libflutter_linux_gtk.so` exports LLVM libunwind's `_Unwind_*` since 3.50 ([flutter#196402](https://github.com/flutter/flutter/issues/196402)). With the engine first in the runner's `NEEDED`, it answers LuaJIT's `_Unwind_RaiseException` while libgcc answers the rest, so a Lua error inside one of mpv's built-in scripts (system mpv on Arch is built with LuaJIT) killed the app with SIGSEGV at a seek or a quality change. `linux/runner/CMakeLists.txt` links `libgcc_s` before the engine. Remove that once a stable Flutter carries [#196451](https://github.com/flutter/flutter/pull/196451) (`nm -D --defined-only` on the engine lists no `_Unwind_`).

**Flutter 3.50.2 (2026-12-06).** Its Linux change ([flutter#197353](https://github.com/flutter/flutter/pull/197353), for [#101591](https://github.com/flutter/flutter/issues/101591) and [#196529](https://github.com/flutter/flutter/issues/196529), high CPU use and lockups) leaves Flutter's subsurface desynchronized from the window except while it resizes, and stops holding a lock while it waits for GTK. It doesn't add vsync: Flutter still presents on its own timer, so the 60 Hz hitch (docs/PLAYER_PERF.md) stays. Checked: the window is drawn whole and the video says H/W (Wayland); the player tests pass (`player_test` once missed its keyboard seek in four runs: the keys never arrived, nothing to do with rendering); on this PC, the perf test's 4K clip on 3.50.1 and then 3.50.2: 2640 / 2635 frames, 0 dropped or late, start 722 / 692 ms, raster p50 15.7 / 2.3 ms, p90 31.5 / 38.9 ms. The laptop's cadence: PLAYER_PERF.md §6. The engine still exports `_Unwind_*` (10 symbols; #196451 isn't in 3.50.2), so the runner keeps linking `libgcc_s` first.

**Flutter 3.50.2 on Android (2026-12-07/08).** The phone (OnePlus, Impeller): `player_perf_test` matches the baseline (4K raster p90 3.6–4.9 ms, 631 MB); `scroll_perf_test` passes, with the grid fling's raster over budget at 0.9–1.2% of frames against 0.1% (no frame over 16 ms); `player_test`, the download tests and a release smoke test (`tool/android_smoke.py`) pass. The TV (TCL, still Skia): the release's 4K cadence is as good as before (TV.md §9), `tv_perf_test` passes, memory as before (MEMORY.md M3). Found and fixed along the way: a download resume that restarted from 0 on Android (DOWNLOADS.md §5.5 item 8), TalkBack buttons that couldn't be pressed, Settings cut off in a sideways phone's rail, and layout at big text sizes (DESIGN.md §8).

**X11 renders video on the CPU (found 2026-12-06, on 3.50.1 as well): not fixed, by decision.** With `GDK_BACKEND=x11` the log says "S/W rendering" (the EGL fix above finds the display on Wayland only; 1910–1964 frames in the perf test instead of ~2640). Only Wayland is supported on Linux (the owner, 2026-12-06), so it stays.

`integration_test/player_engine_test.dart -d <phone>` runs the live engine checks (playback, quality switch, 4K, subtitles) on ExoPlayer. The mpv spike and 4K tests were removed at M9.

## 14. Risks and open questions

| Risk | Plan |
|---|---|
| ~~Non-fast-start 1080p files start slowly~~ | ✅ M0: no slower than fast-start files (about 1 s) |
| ~~The hybrid subtitles don't work~~ | ✅ M0: they work on Linux. Android draws plain tracks only (decision 7) |
| ~~libass on desktop ignores `sub-fonts-dir` set after start~~ | ✅ M0: works on Linux |
| 4K is too heavy for some phones (decoder or memory) | Hardware decoding by default. On decoder errors, fall back once and then offer 1080p. The always-visible chip makes the cause clear |
| Errors from mpv are strings, not codes | ✅ M0: don't parse them. Any open failure goes through the same recovery (fresh URLs, then the error view) |
| ~~Video output on real Android phones~~ | ✅ Decision 7: ExoPlayer in a texture renders and plays 4K smoothly on the owner's phone |
| ExoPlayer's failures differ from mpv's | It stops on every error and resets its position; handled with `errorsStopPlayback` (§6) and a unit test. A minute in airplane mode recovers on the phone (2026-11-19); the 403 check is still to do (§13) |
| Some Android phones can't decode 4K in hardware | ExoPlayer can't fall back to software like mpv, so the decoder fallback goes to a lower quality (§6, M9) |
| Windows has no dev machine yet | M8 needs a Windows machine or VM. The NVIDIA Linux bug (AGENTS.md) doesn't affect Windows |
| **Linux: the UI over a playing video ran at ~25 fps** *(measured 2026-11-26; fixed 2026-11-27)* | media_kit_video's Linux texture calls `mpv_render_context_render` on Flutter's raster thread, and libmpv blocks it until each frame's display time: the raster thread took ~35 ms once per video frame (p90 36 ms, half the frames over 16 ms, at 4K and 1080p alike; the render itself is 0.3 ms), so the controls, seek bar and menus ran at ~25 fps. **Why no design keeps both on every screen:** Flutter's Linux embedder draws on a fixed 60 Hz clock (16.667 ms between frames, measured on this PC's 200 Hz VRR screen). Blocking makes the swap happen at the frame's exact time, which a VRR screen shows exactly (41.7 ms apart); not blocking shows each frame at the next 60 Hz tick (33/50 ms apart), the same as any 60 Hz screen shows anyway. The rejected experiments of 2026-11-26 (`BLOCK_FOR_TARGET_TIME=0`, `video-timing-offset=0`, a pacing thread: frames 31–52 ms apart) were that 60 Hz cadence, with 0 dropped or late frames. A render thread of its own would put every frame on the ticks too, for a much bigger change. **The fix:** block only while the video is alone on screen. `PlayerScreen` tells the engine (`PlayerEngine.setVideoAlone`) whether anything is over the video (controls, menus, scrubbing, notes, Up next, a pinned Skip intro, loading); going alone waits for the controls' fade. Our copy of media_kit_video (`third_party/`) passes it to mpv. With the controls up, Flutter's raster thread is now p90 1.0 / p99 1.5 ms (was 34.8 / 36.2) and no frame misses its budget (was 95 of 436); fading and scrubbing the same (`build/memory/alone-pc-player_perf.json`). With them hidden it blocks as before: raster p90 36 ms, 0 dropped, late or stalled, start and seeks unchanged (`*-perf-local-alone`). The cost: on a VRR or high-refresh screen the video shows at the 60 Hz cadence while the controls are up. On a plain 60 Hz screen (the laptop) nothing changes for the video. Re-check when Flutter's Linux embedder gets real vsync: then a render thread could keep both |
| **Linux 60 Hz: a hitch every few seconds** *(the plan: [`PLAYER_PERF.md`](PLAYER_PERF.md); measured 2026-12-02, the laptop; the owner: "it's better but still visible, on the laptop only")* | Not a dropped or late frame: mpv's counters stay 0 (The Odyssey's live 4K and a 4K 23.976 fps test clip, inside the AppImage). A 60 fps screen recording (`tool/screen_cadence.py`) shows each frame for 2 or 3 refreshes, but about 7 times in 20 s a frame stays 4 and the next 1, in clusters. The same on Flutter 3.47.9 and 3.50.1; plain mpv on the same laptop and clip: no 1s and one 4. The cause is the row above: our frames reach the screen on Flutter's own 60 Hz timer, which isn't tied to the display's refresh, so a frame due near a refresh boundary sometimes misses it. On this PC's 200 Hz VRR screen the same error is ≤ 5 ms and invisible. **Measured exactly** (2026-12-02) with `tool/cadence_clip.sh`'s clip, each frame showing its number, played by a perf-test AppImage (`tool/cadence_appimage.sh`) and read with `tool/screen_cadence.py --numbered`. Laptop, ~21 s of 4K: our player 24 hitches (≈ 67 a minute), 0 skipped; plain mpv 0. **mpv's display sync (tried, dropped):** `video-sync=display-resample` with the monitor's rate (capped at Flutter's 60) and `mpv_render_context_report_swap` after each render: 16 hitches and 1 skipped frame, mpv mistimed 59 and late 3 (this PC: mistimed 131), raster p90 5 ms instead of 29 (no waiting). It times frames to Flutter's renders, which aren't the display's. **Next (the owner, 2026-12-02): the video in its own Wayland subsurface.** **Finished in V3 (2026-12-07): on by default on Wayland, `CINEMAKOM_VIDEO_LAYER=0` for the texture; scheduled presentation, fits in mpv, synchronized resizes, the texture as the fallback (PLAYER_PERF.md §5–§7).** **Prototype** (`third_party/media_kit_video/linux/video_layer.cc`, then on with `CINEMAKOM_VIDEO_LAYER=1`, Wayland only): a subsurface placed above the window and below Flutter's (Flutter 3.50 draws a Wayland window into a subsurface cleared to transparent each frame, `fl_view_renderer_subsurface.cc`), taking no input, with its own render thread that swaps on the compositor's frame callbacks (`eglSwapInterval(1)`: one swap every 16.67 ms measured on the laptop) and reports each swap to mpv; the player shows no texture and its `Scaffold` is transparent (`PlayerEngine.videoUnderApp`). Found on the way: mpv leaves the surface's alpha at 0 (the compositor showed the window under it: black), so the thread sets it opaque; and a texture left in the tree covered the layer and rendered mpv from a second thread. Flutter's controls, seek bar and subtitles draw over it (screenshots, `player_perf_test` passes). **Measured** with the numbered clip, ~21 s each: this PC (120 Hz, each frame should stay 5 refreshes): texture 28 hitches, layer **4** (mistimed 2), plain mpv windowed 36. Laptop (60 Hz): texture 42, layer with display sync 20–34 (`4222` bursts, mpv mistimed 53–81, also when rendering every refresh), layer with audio sync (`CINEMAKOM_VIDEO_LAYER_SYNC=audio`) 20 (single `41`s, nothing mistimed), plain mpv **0**. Raster p90 0.5–0.9 ms with the layer (Flutter never waits on mpv). **Open:** on the laptop the layer halves the hitches but doesn't reach mpv's 0: mpv's display sync picks the wrong pattern there, and audio sync still lets a frame due near a refresh boundary miss it. Plain mpv schedules each frame for a chosen refresh from the compositor's presentation times; the layer can do the same (each frame's target time from `MPV_RENDER_PARAM_NEXT_FRAME_INFO`, the refresh grid from the swaps). Then the rest: resizing and scale, fit modes in mpv, the page transition, the window's surface being recreated, fallbacks, tests |
| **TV: slow 4K start and far seeks** *(measured 2026-11-29, the TCL, docs/MEMORY.md M2's baseline)* | Even with the stream served on the LAN (no internet): start 4.7–7.2 s, seeks −10 s 1.4–1.7 s, −30 s 3.4–3.9 s, +10 s 0.3–2.4 s, +5 min 4.1–4.8 s, so −30 s and +5 min miss §1's 2 s. Over the CDN it's no slower, so it's the device. Likely the MediaTek decoder opening 4K, and ExoPlayer's exact seeks decoding from the keyframe before the target. **A separate player task (owner, 2026-11-29), not the memory plan's.** Levers to try, each with and without in one install on the local stream (`MEMORY_STREAM` through `adb reverse`), and with `tool/tv_cadence.sh`: seeking to the nearest keyframe (`SeekParameters.CLOSEST_SYNC`/`PREVIOUS_SYNC`: faster, but it lands a few seconds off), and ExoPlayer's start buffer (`bufferForPlaybackMs`) |
| Possible 4K micro-stutter on weaker Windows 11 PCs *(unproven, 2026-11-26)* | Not reproduced on RTX 5070 (`d3d11va`, 0 dropped frames, `raster p95 = 0.56 ms`). Measure `hwdec-current` and drop counts on weaker hardware before changing defaults; see `docs/PACKAGING.md` §4 (Windows ANGLE double-4K `CopyResource` + `glFinish()` and `video-timing-offset=0` are Windows-only; `hwdec=auto` fallback and `framedrop=vo` are shared with Linux; Android uses ExoPlayer and is unaffected) |
| `volume_controller` and `screen_brightness` differ between Android and iOS | Wrap them in the gesture layer only, and test both platforms when iOS starts (PLAN.md Phase 6) |

## 15. M9 results (2026-11-19)

**Frame times on the owner's phone** (OnePlus CPH2423, 120 Hz), profile mode, **4K Avengers: Endgame playing on ExoPlayer**, from `integration_test/player_perf_test.dart`:

| Scenario | Frames | UI p99 | Raster p99 | Slowest | Over 8.3 ms |
|---|---|---|---|---|---|
| Playing, controls up (clock and seek bar ticking) | 957 | 2.4 ms | 7.3 ms | 10.4 ms | 0.3% |
| Controls fading in and out | 503 | 4.4 ms | 7.5 ms | 10.3 ms | 0.2% |
| Scrubbing the seek bar with previews | 598 | 1.0 ms | 5.4 ms | 6.1 ms | 0% |
| Opening and closing the quality menu | 729 | 7.2 ms | 8.0 ms | 13.0 ms | 0.7% |

No frame came near 16.7 ms, the §1 target (60 fps); the controls nearly hold 120 Hz. The decoder ran 3840×2160 at 24 fps with no dropped frames. **Memory:** 633–720 MB (RSS) after a minute of 4K.

**The §1 targets:**

| Area | Result |
|---|---|
| Start | About 1 s on Linux (M0). On the phone, 4K starts within seconds (owner) |
| Seeking | Inside the buffer: instant. Outside: 0.7–1.0 s on Linux (M0). One deep seek in a 2.5 h film took over 30 s once in three end-to-end runs (a slow CDN node) |
| Never stuck | Every failure ends in a message with Try again (or Back): expired URLs, dropped connections (ExoPlayer and mpv), early "completed", failed opens, decoder errors, API errors (30 s timeout, one retry) |
| Never lose progress | Saved every 10 s, on pause, seek, episode change, exit and when the app goes to the background (M4, checked with a force-stop) |
| Smooth controls | Above |
| Switching keeps your place | Unit and widget tests; checked on the phone (M3, M5) |
| Works everywhere | Android, Linux and Windows (2026-12-02, §9.2), touch and keyboard/mouse, English and Arabic (RTL pass on Linux screenshots); iOS comes with Phase 6 |

**Tests:** `integration_test/player_test.dart` (the player end to end on the live API: a movie and an episode) passes on Linux, and on Windows with `player_engine_test.dart` (2026-12-02, mpv decoding with d3d11va; `player_engine_test` expected 1080p from before 4K became the default, #7, and now expects 2160p). The M0 spike and the mpv 4K test were removed.

**Still open after M9** (none of them block Phase 6):
- ~~**Windows:** never run (no machine). Check every shortcut in §9.2, the mouse, full screen and playback.~~ Done 2026-12-02 (§9.2), and the integration tests pass there.
- **iOS:** comes with Phase 6. The mpv "mobile" values in §5 were measured on Android before decision 7; check them there, along with audio_session (silent switch, interruptions) and the gestures (`volume_controller`, `screen_brightness`, §14).
- **§13 checks 1 and 3 on the phone:** a few seconds of airplane mode mid-play, and a forged URL signature (debug build). The code paths are covered by unit tests.
- **The manual checks before release (§11)** that are left: a 2-hour 4K movie on desktop, and a full anime season playing through by itself on the phone (plain subtitles; styled ones are desktop only).
- **Later, outside this plan (§12):** picture-in-picture, casting, background audio, lock-screen controls, long-press for 2×.

