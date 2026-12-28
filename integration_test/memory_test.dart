// The app's memory over a session (docs/MEMORY.md §4): profile mode, live
// API, the real engine (mpv on desktop, ExoPlayer on Android), the phone or
// TV UI as the device has it. Three scenarios:
//
//   cycle   open a 4K video, play PLAY_SECONDS, close, wait 30 s; CYCLES
//           times. Does closing give memory back (T1), and do ten videos
//           use more than one (T2)?
//   browse  Home three times, 3 genre pages scrolled far, 10 titles, then
//           IDLE_MINUTES idle. Does browsing level off (T3)?
//   long    LONG_MINUTES of 4K with seeks and a quality switch (T4).
//   perf    PERF_ROUNDS times: open 4K, play 60 s, seek −10 s, −30 s,
//           +10 s and +5 min, play 30 s, close. The performance baseline
//           (§2.1): time to the first frame, each seek's time, frames
//           dropped and late, stalls, and the return to the page.
//   starts  STARTS times: open 4K, play 5 s, close, wait 12 s. Only the
//           time to the first frame and the return to the page, with
//           enough rounds to tell a change in start from the network's
//           noise (perf has 3).
//   images  the image cache's cap (fix 5): a warm-up pass, then one round
//           per cap in IMAGE_CACHES (MB, in turn, so with and without come
//           from one install): Home down and back up, a genre grid down and
//           back up, a title and back. Each round: the memory the cap
//           leaves, the images decoded again (neither cached nor on
//           screen), how long some were loading, and the frame times.
//   seeks   PERF_ROUNDS times: eleven seeks of 10 s to 5 min, each timed,
//           with how far from its target it landed (from about minute 1
//           to 7 of the film; ~2 min).
//   layer   the video layer on screen (Linux, docs/PLAYER_PERF.md V3):
//           open, the three fits, paused, full screen and back, a pause
//           for the window to be resized from outside, the window hidden
//           and shown, close, open again, close. Each step prints
//           `LAYER_STEP <name>` and waits, for a watcher that takes a
//           screenshot (or resizes the window) when it sees the line.
//   download  a 1080p download (into build/memory on desktop, an in-memory
//           database), sampled for DOWNLOAD_MINUTES (it finishes in a few
//           on a fast connection, and the rest shows what it keeps), then
//           deleted (§3.5).
//
// Every run also lists the Dart classes whose instances grew most from
// start to end (`classes` in the report).
//
// On Linux every sample also has glibc's own count of the memory it has
// handed out and the freed memory it keeps for reuse (`mallinfo2`), and
// MEMORY_TRIM=true adds a "trimmed" sample after each close: the same,
// after `malloc_trim(0)` gave the kept memory back (§4.4). On Android it's
// after Java's garbage was collected (MainActivity's `collectGarbage`).
//
//   fvm flutter drive --profile -d linux \
//     --driver=test_driver/memory_driver.dart \
//     --target=integration_test/memory_test.dart \
//     --dart-define=MEMORY_SCENARIO=cycle
//
// On a phone or TV add --no-dds and -d <device-id>. `flutter drive`
// reinstalls the app there, which wipes its data. The driver writes
// build/memory/<device>-<ui>-<scenario>.json and prints the table
// (tool/memory_report.dart).
//
// Without the driver (the built app run by itself, say on another machine
// over SSH) it still runs, and prints the report as one `MEMORY_JSON` line:
// save it as a .json file for tool/memory_report.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/catalog_providers.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/diagnostics/memory.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_providers.dart';
import 'package:cinemakom/core/platform/app_dirs.dart';
import 'package:cinemakom/core/platform/app_info.dart';
import 'package:cinemakom/core/platform/freed_memory.dart';
import 'package:cinemakom/core/platform/full_screen.dart';
import 'package:cinemakom/core/platform/image_memory.dart';
import 'package:cinemakom/core/platform/platform_info.dart';
import 'package:cinemakom/core/storage/image_cache.dart';
import 'package:cinemakom/core/player/media_kit_engine.dart';
import 'package:cinemakom/core/storage/database.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_details.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/playback_request.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/data/repositories/media_repository.dart';
import 'package:cinemakom/features/player/player_controller.dart';
import 'package:cinemakom/features/player/player_state.dart';
import 'package:cinemakom/main.dart' show noRetry;
import 'package:cinemakom/tv/tv_app.dart';
import 'package:cinemakom/tv/tv_router.dart';
import 'package:cinemakom/tv/widgets/tv_image.dart';
import 'package:drift/native.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vm_service/vm_service.dart' as vm;
import 'package:vm_service/vm_service_io.dart';
import 'package:window_manager/window_manager.dart' show WindowManager;

const scenario = String.fromEnvironment(
  'MEMORY_SCENARIO',
  defaultValue: 'cycle',
);
const cycles = int.fromEnvironment('CYCLES', defaultValue: 10);
const playSeconds = int.fromEnvironment('PLAY_SECONDS', defaultValue: 60);
const longMinutes = int.fromEnvironment('LONG_MINUTES', defaultValue: 20);
const idleMinutes = int.fromEnvironment('IDLE_MINUTES', defaultValue: 10);
const quality = int.fromEnvironment('MEMORY_QUALITY', defaultValue: 2160);
const trim = bool.fromEnvironment('MEMORY_TRIM');
const appDirs = bool.fromEnvironment('MEMORY_APP_DIRS', defaultValue: true);

/// `give_back`: the perf scenario turns FreedMemory off for odd rounds and
/// on for even ones, so with and without come from one install and the
/// same minutes of network (PERF_ROUNDS=6 gives three of each). Each
/// round's row says which (`ab`). The setting is for that round's close,
/// so it also touches the next round's start.
const ab = String.fromEnvironment('MEMORY_AB');
const perfRounds = int.fromEnvironment('PERF_ROUNDS', defaultValue: 3);
const startRounds = int.fromEnvironment('STARTS', defaultValue: 10);

/// `hold_wait` in the images scenario: odd rounds without the TV's wait
/// for a held key (`TvArtwork.holdWait` zero), even ones with it
/// (HOLD_WAIT_MS, default the app's own).
const holdWaitMs = int.fromEnvironment('HOLD_WAIT_MS', defaultValue: -1);

/// The images scenario: one hold wait per round, in ms (as many as
/// IMAGE_CACHES), for comparing several in one install. Overrides
/// MEMORY_AB=hold_wait.
const holdWaits = String.fromEnvironment('HOLD_WAITS');

/// The images scenario: every round starts with no artwork decoded or on
/// disk, as a first visit does, so its posters come over the network (the
/// TV's pile-up of loads, docs/MEMORY.md finding 20, needs that).
const imagesCold = bool.fromEnvironment('IMAGES_COLD');

/// The images scenario's rounds, each its own settings, `;` between rounds:
/// `cap=100,files=200,fetch=10,wait=1000,first=0` (the image cache in MB,
/// the disk cache's files, downloads at once, the TV's hold wait and
/// off-screen wait in ms, `cold=1` to start it from empty caches; what a
/// round leaves out keeps the app's own).
/// Overrides IMAGE_CACHES and HOLD_WAITS.
const imageRounds = String.fromEnvironment('IMAGE_ROUNDS');

/// The images scenario's caps, in MB, one round each in this order.
const imageCaches = String.fromEnvironment(
  'IMAGE_CACHES',
  defaultValue: '100,50,100,50',
);

/// A URL to play instead of the CDN's stream: the same file served from
/// this machine (`tool/serve_video.py`), so start and seek times show the
/// player and not the internet. The player's other lookups (details,
/// subtitles, seek previews) answer at once too, since it waits for them
/// before opening the stream.
const localStream = String.fromEnvironment('MEMORY_STREAM');
const downloadMinutes = int.fromEnvironment(
  'DOWNLOAD_MINUTES',
  defaultValue: 10,
);

/// How long after closing the player a "closed" sample waits (T1).
const afterClose = Duration(seconds: 30);

/// Avengers: Endgame: 4K, as in the perf tests. MEMORY_VIDEO plays another
/// title's stream instead (its id), from the same point. MEMORY_START is the
/// minute it starts at: an earlier one lets a [localStream] be short.
const request = PlaybackRequest(
  item: MediaItem(
    id: String.fromEnvironment('MEMORY_VIDEO', defaultValue: '301561'),
    title: LocalizedText(en: 'Avengers: Endgame'),
    kind: VideoKind.movies,
  ),
  start: Duration(
    minutes: int.fromEnvironment('MEMORY_START', defaultValue: 20),
  ),
);

void main() {
  // Before anything else makes the binding: its image cache counts loads.
  _Binding();
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // As the app starts it: an AppImage-style bundle uses its own libmpv.
  if (!Platform.isAndroid) initMediaKit();

  Future<void> wait(Duration d) => binding.delayed(d);

  testWidgets('memory: $scenario', timeout: const Timeout(Duration(hours: 3)), (
    tester,
  ) async {
    // As `main` does: on Android, ask whether this is a TV (its own UI).
    await initPlatformInfo();
    sizeImageCache();
    final tv = useTvUi;
    if (tv && !isAndroid) {
      // A desktop dry run of the TV UI gets the TV's 960 × 540 dp canvas.
      tester.view
        ..physicalSize = const Size(1920, 1080)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
    }
    final heap = await _DartHeap.connect();
    // Desktop: under build/, not the temp folder (RAM on many Linuxes).
    // Absolute: the downloader reads a relative folder from `/`.
    final downloadDir = isDesktop
        ? (Directory('build/memory/download').absolute
            ..createSync(recursive: true))
        : Directory.systemTemp.createTempSync('cinemakom-memory');
    // Desktop: the app's folders on disk, as `initAppDirs` gives the real
    // app. Without them mpv's disk cache goes to the temp folder (tmpfs on
    // this PC), and the posters' disk cache to the package's default.
    // MEMORY_APP_DIRS=false leaves them unset, as the test ran before
    // 2026-11-26 (the cache in the temp folder), to compare.
    if (isDesktop && appDirs) {
      final root = Directory('build/memory/appdirs').absolute.path;
      String dir(String name) =>
          (Directory('$root/$name')..createSync(recursive: true)).path;
      AppDirs.debugCurrent = AppDirs(
        data: dir('data'),
        cache: dir('cache'),
        state: dir('state'),
        videos: dir('videos'),
      );
      addTearDown(() => AppDirs.debugCurrent = null);
    }
    final downloadDb = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      await downloadDb.close();
      if (downloadDir.existsSync()) downloadDir.deleteSync(recursive: true);
    });
    final clock = Stopwatch()..start();

    /// The open player's controller (null while none is open), for its
    /// frame counters and the stall watch.
    PlayerController? live;

    /// Stalls (P3): rebuffering while playing, outside the few seconds a
    /// seek, an open or a quality switch is allowed (they rebuffer by
    /// design). Polled, as the controller's state is.
    var stalls = 0;
    var stallMs = 0;
    var quietUntil = DateTime.now();
    DateTime? stalledAt;
    void quiet([Duration d = const Duration(seconds: 6)]) =>
        quietUntil = DateTime.now().add(d);
    final stallWatch = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final PlayerState st;
      try {
        st = live!.state;
      } on Object {
        // No player open, or it was just disposed.
        stalledAt = null;
        return;
      }
      final now = DateTime.now();
      final stalled =
          st.phase == PlayerPhase.ready &&
          st.buffering &&
          now.isAfter(quietUntil);
      if (stalled && stalledAt == null) {
        stalledAt = now;
        stalls++;
      } else if (!stalled && stalledAt != null) {
        stallMs += now.difference(stalledAt!).inMilliseconds;
        stalledAt = null;
      }
    });
    addTearDown(stallWatch.cancel);
    final samples = <Map<String, Object?>>[];

    /// One sample. [gc] collects Dart's garbage first, so the heap shows
    /// what is really kept.
    Future<void> sample(String label, {bool gc = false}) async {
      // The process first: asking the VM for its allocation profile (the
      // forced GC) costs it 30–40 MB for a moment.
      final memory = await readMemory();
      final glibc = _Glibc.instance?.read();
      final dart = await heap?.read(gc: gc);
      final frames = await live?.engine.frameStats();
      final row = {
        'label': label,
        't_s': clock.elapsed.inSeconds,
        ...memory.toJson(),
        ...?dart,
        ...?glibc,
        ...?frames,
        if (frames != null) ...{'stalls': stalls, 'stall_ms': stallMs},
        if (!isAndroid) 'players': MediaKitEngine.livePlayers,
      };
      samples.add(row);
      debugPrint('memory ${row['t_s']}s $label: ${memory.describe()}');
    }

    /// With MEMORY_TRIM, after a "closed" sample: glibc gives back the
    /// freed memory it keeps (Linux), or Java collects its garbage
    /// (Android), and a "trimmed" sample shows what's left.
    Future<void> trimmed(String label) async {
      if (!trim) return;
      if (isAndroid) {
        // Android: Java's garbage collected, then time for the runtime to
        // hand freed pages back.
        await collectJavaGarbage();
        await wait(const Duration(seconds: 5));
      } else {
        final glibc = _Glibc.instance;
        if (glibc == null) return;
        glibc.trim();
        await wait(const Duration(seconds: 2));
      }
      await sample(label);
    }

    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [
          preferenceStoreProvider.overrideWith(
            (ref) => MemoryPreferenceStore({
              PreferenceKeys.language: 'en',
              PreferenceKeys.defaultQuality: quality,
            }),
          ),
          libraryRepositoryProvider.overrideWithValue(
            MemoryLibraryRepository(),
          ),
          if (localStream.isNotEmpty)
            mediaRepositoryProvider.overrideWith(
              (ref) => _LocalStream(ref.watch(apiClientProvider)),
            ),
          // The download scenario keeps away from the real downloads.
          if (scenario == 'download') ...[
            appDatabaseProvider.overrideWithValue(downloadDb),
            downloadRootProvider.overrideWithValue(
              () async => (baseDirectory: 'root', directory: downloadDir.path),
            ),
          ],
        ],
        child: tv ? const TvApp() : const CinemakomApp(),
      ),
    );
    // Home's first rows and their artwork.
    await wait(const Duration(seconds: 10));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(tv ? TvApp : CinemakomApp)),
    );
    final GoRouter router = container.read(
      tv ? tvRouterProvider : routerProvider,
    );
    await sample('start', gc: true);
    final classesAtStart = await heap?.classes();

    PlayerState player() => container.read(playerControllerProvider(request));

    /// Whether the player screen has made its controller. Reading it before
    /// would make one of its own, which Riverpod throws away at once
    /// (`autoDispose`), and the screen then makes another.
    bool screenUp() => container.read(playerControllerProvider(request).exists);

    /// Opens the player and waits for it to play; returns how long that
    /// took (P2: time to the first frame).
    Future<int> openPlayer() async {
      final started = DateTime.now();
      quiet(const Duration(seconds: 60));
      router.push('${AppRoutes.watch}/${request.videoId}', extra: request);
      final end = DateTime.now().add(const Duration(seconds: 60));
      while (!(screenUp() &&
          player().phase == PlayerPhase.ready &&
          player().playing)) {
        if (DateTime.now().isAfter(end)) fail('the video never played');
        await wait(const Duration(milliseconds: 50));
      }
      final ms = DateTime.now().difference(started).inMilliseconds;
      live = container.read(playerControllerProvider(request).notifier);
      quiet();
      return ms;
    }

    /// Closes the player; returns how long until the page under it had
    /// every image on screen decoded again (P5).
    Future<int> closePlayer() async {
      live = null;
      final started = DateTime.now();
      router.pop();
      final cache = PaintingBinding.instance.imageCache;
      // The route's pop animation, then nothing left to decode.
      await wait(const Duration(milliseconds: 100));
      final end = DateTime.now().add(const Duration(seconds: 20));
      while (cache.pendingImageCount > 0 && DateTime.now().isBefore(end)) {
        await wait(const Duration(milliseconds: 16));
      }
      return DateTime.now().difference(started).inMilliseconds;
    }

    /// Seeks by [delta] and waits until it plays again from there; returns
    /// how long that took (P2), or -1 if it didn't within 20 s. [landed] is how
    /// far from there it was then.
    var landed = Duration.zero;
    Future<int> timedSeek(Duration delta) async {
      final c = live!;
      final from = c.engine.currentPosition;
      final target = from + delta;
      quiet(const Duration(seconds: 30));
      final started = DateTime.now();
      await c.seekBy(delta);
      final end = started.add(const Duration(seconds: 20));
      var last = Duration.zero;
      var ms = -1;
      while (DateTime.now().isBefore(end)) {
        final st = c.state;
        final pos = c.engine.currentPosition;
        // A long jump lands on the nearest keyframe on Android, up to about
        // 5 s off (Endgame's are at most 10.4 s apart).
        final there = (pos - target).abs() < const Duration(seconds: 6);
        if (there &&
            st.playing &&
            !st.buffering &&
            pos > last &&
            last > Duration.zero) {
          ms = DateTime.now().difference(started).inMilliseconds;
          landed = pos - target;
          break;
        }
        last = there ? pos : Duration.zero;
        await wait(const Duration(milliseconds: 50));
      }
      quiet();
      return ms;
    }

    final keys = _Keys(wait);
    final perf = <Map<String, Object?>>[];

    switch (scenario) {
      case 'cycle':
        for (var i = 1; i <= cycles; i++) {
          await openPlayer();
          await wait(const Duration(seconds: playSeconds));
          await sample('playing #$i (${player().quality?.label})');
          await closePlayer();
          await wait(afterClose);
          await sample('closed #$i', gc: true);
          await trimmed('trimmed #$i');
        }
      case 'browse':
        final genres = (await container.read(genresProvider.future))
            .take(3)
            .toList();
        for (var pass = 1; pass <= 3; pass++) {
          tv ? await keys.browseTvHome() : await _scrollAll(tester, wait);
          await sample('home pass $pass');
        }
        var titles = 0;
        for (final genre in genres) {
          router.push('${AppRoutes.home}/genre/${genre.id}', extra: genre);
          await wait(const Duration(seconds: 4));
          // About 10 pages of 30 titles, loading as it goes.
          tv
              ? await keys.hold(LogicalKeyboardKey.arrowDown, repeats: 120)
              : await _scrollAll(tester, wait, steps: 40, back: false);
          await sample('genre ${genre.id} scrolled');
          for (var i = 0; i < (genres.last == genre ? 4 : 3); i++) {
            tv ? await keys.press(keys.ok) : await _openPoster(tester, i);
            await wait(const Duration(seconds: 4));
            tv ? await keys.press(LogicalKeyboardKey.escape) : router.pop();
            await wait(const Duration(seconds: 1));
            titles++;
            if (tv) await keys.press(LogicalKeyboardKey.arrowRight);
          }
          router.pop();
          await wait(const Duration(seconds: 2));
        }
        await sample('after $titles titles', gc: true);
        for (var half = 1; half <= idleMinutes * 2; half++) {
          await wait(const Duration(seconds: 30));
          await sample('idle ${half * 30} s', gc: half == idleMinutes * 2);
        }
        await trimmed('trimmed');
      case 'long':
        await openPlayer();
        final controller = container.read(
          playerControllerProvider(request).notifier,
        );
        for (var half = 1; half <= longMinutes * 2; half++) {
          await wait(const Duration(seconds: 30));
          final minute = half / 2;
          // None in the last 5 minutes, which T4 measures.
          if (minute == 5 || minute == 10 || minute == 14) {
            await timedSeek(const Duration(minutes: 5));
          }
          if (minute == 8) {
            // Down one quality and straight back up.
            final sources = player().sources;
            final now = player().quality;
            final lower = sources.where((s) => s != now).firstOrNull;
            if (lower != null && now != null) {
              quiet(const Duration(seconds: 60));
              await controller.selectQuality(lower);
              await wait(const Duration(seconds: 20));
              await controller.selectQuality(now);
              await wait(const Duration(seconds: 20));
              live = container.read(playerControllerProvider(request).notifier);
              quiet();
            }
          }
          await sample('playing ${half * 30} s (${player().quality?.label})');
        }
        await closePlayer();
        await wait(afterClose);
        await sample('closed', gc: true);
        await trimmed('trimmed');
      case 'perf':
        for (var r = 1; r <= perfRounds; r++) {
          final startMs = await openPlayer();
          await wait(const Duration(seconds: 5));
          // P4 while the video plays: Flutter's own frame timings (build and
          // raster), from 5 s after the start to the end of the minute.
          final timings = _FrameTimes()..start();
          await wait(const Duration(seconds: 55));
          final ui = timings.stop();
          await sample('playing #$r (${player().quality?.label})');
          final seeks = {
            'seek_back_10s_ms': await timedSeek(const Duration(seconds: -10)),
            'seek_back_30s_ms': await timedSeek(const Duration(seconds: -30)),
            'seek_fwd_10s_ms': await timedSeek(const Duration(seconds: 10)),
            'seek_fwd_5m_ms': await timedSeek(const Duration(minutes: 5)),
          };
          await wait(const Duration(seconds: 30));
          await sample('after seeks #$r');
          final frames = await live?.engine.frameStats() ?? const {};
          if (ab == 'give_back') FreedMemory.debugEnabled = r.isEven;
          final returnMs = await closePlayer();
          perf.add({
            'round': r,
            'start_ms': startMs,
            ...seeks,
            'return_ms': returnMs,
            ...frames,
            ...ui,
            'stalls': stalls,
            'stall_ms': stallMs,
            if (ab == 'give_back') 'ab': r.isEven ? 'on' : 'off',
          });
          debugPrint('perf #$r: ${perf.last}');
          await wait(const Duration(seconds: 10));
          await sample('closed #$r', gc: true);
        }
      case 'seeks':
        await openPlayer();
        await wait(const Duration(seconds: 4));
        final times = <int, List<int>>{};
        for (var r = 1; r <= perfRounds; r++) {
          // From about minute 1 to 7 and back, seconds.
          for (final by in [
            10,
            10,
            -10,
            30,
            -30,
            60,
            -60,
            300,
            -240,
            120,
            -180,
          ]) {
            final ms = await timedSeek(Duration(seconds: by));
            (times[by] ??= []).add(ms);
            debugPrint('seek $by s: $ms ms, ${landed.inMilliseconds} ms off');
            await wait(const Duration(seconds: 2));
          }
        }
        debugPrint('SEEKS $times');
        await closePlayer();
      case 'layer':
        Future<void> step(String name, {int seconds = 3}) async {
          debugPrint('LAYER_STEP $name');
          await wait(Duration(seconds: seconds));
        }
        await openPlayer();
        await wait(const Duration(seconds: 4));
        await step('playing');
        final c = live!;
        for (final fit in [VideoFit.fill, VideoFit.stretch, VideoFit.fit]) {
          c.setFit(fit);
          await wait(const Duration(milliseconds: 1500));
          await step('fit-${fit.name}');
        }
        await c.pause();
        await wait(const Duration(seconds: 1));
        await step('paused');
        // A paused video must still follow the fit.
        c.setFit(VideoFit.fill);
        await wait(const Duration(seconds: 1));
        await step('paused-fill');
        c.setFit(VideoFit.fit);
        await c.play();
        final fullScreen = container.read(fullScreenProvider);
        await step('fullscreen-in', seconds: 0);
        fullScreen.set(true);
        await wait(const Duration(seconds: 3));
        await step('fullscreen');
        await step('fullscreen-out', seconds: 0);
        fullScreen.set(false);
        await wait(const Duration(seconds: 3));
        await step('windowed');
        // The watcher resizes the window meanwhile.
        await step('resize', seconds: 25);
        final window = WindowManager.instance.getCurrent();
        window?.hide();
        await wait(const Duration(seconds: 2));
        window?.show();
        await wait(const Duration(seconds: 3));
        await step('shown-again');
        await step('closing', seconds: 0);
        await closePlayer();
        await wait(const Duration(seconds: 2));
        await step('closed');
        await openPlayer();
        await wait(const Duration(seconds: 4));
        await step('reopened');
        await closePlayer();
        await wait(const Duration(seconds: 2));
        await step('closed-again');
        debugPrint('LAYER_STEP done');
      case 'download':
        final repo = container.read(downloadsRepositoryProvider);
        // The downloads' own log lines, which the test's run would lose.
        final logged = EventLog.instance.changes.listen((_) {
          final e = EventLog.instance.recent.lastOrNull;
          if (e != null && (e.tag == 'downloads' || e.tag == 'error')) {
            debugPrint('log ${e.format()}');
          }
        });
        addTearDown(logged.cancel);
        final choices = (await tester.runAsync(
          () => repo.choices(request.videoId),
        ))!;
        final choice =
            choices.where((c) => c.source.height == 1080).firstOrNull ??
            choices.last;
        debugPrint(
          'memory: downloading ${choice.source.label}, '
          '${((choice.bytes ?? 0) / (1 << 20)).round()} MB',
        );
        await tester.runAsync(
          () => repo.download(
            request.item,
            source: choice.source,
            bytes: choice.bytes,
          ),
        );
        for (var half = 1; half <= downloadMinutes * 2; half++) {
          await wait(const Duration(seconds: 30));
          final row = await tester.runAsync(() => repo.get(request.videoId));
          final mb = ((row?.downloadedBytes ?? 0) / (1 << 20)).round();
          await sample(
            'downloading ${half * 30} s ($mb MB, ${row?.status.name})',
          );
        }
        await tester.runAsync(() => repo.delete(request.videoId));
        await wait(afterClose);
        await sample('deleted', gc: true);
      case 'starts':
        for (var r = 1; r <= startRounds; r++) {
          final startMs = await openPlayer();
          await wait(const Duration(seconds: 5));
          if (ab == 'give_back') FreedMemory.debugEnabled = r.isEven;
          final returnMs = await closePlayer();
          perf.add({
            'round': r,
            'start_ms': startMs,
            'return_ms': returnMs,
            'stalls': stalls,
            if (ab == 'give_back') 'ab': r.isEven ? 'on' : 'off',
          });
          debugPrint('start #$r: ${perf.last}');
          // Past FreedMemory's give-back, so the next open doesn't race it.
          await wait(const Duration(seconds: 12));
        }
        await sample('closed', gc: true);
      case 'images':
        final cache = PaintingBinding.instance.imageCache as _CountingCache;
        final budget = tv ? 16667 : 8333;

        /// One stretch of a round: the images it had to decode again, how
        /// long some were still loading (pop-in, roughly: some are just off
        /// screen), how long it took, and the frame times.
        Future<Map<String, Object?>> phase(
          String name,
          Future<void> Function() body,
        ) async {
          final loads = cache.loads;
          final downloads = imageDownloads;
          var pendingTicks = 0;
          var ticks = 0;
          var rssPeak = 0;
          var livePeak = 0;
          final ticker = Timer.periodic(const Duration(milliseconds: 16), (_) {
            if (cache.pendingImageCount > 0) pendingTicks++;
            if (cache.liveImageCount > livePeak) {
              livePeak = cache.liveImageCount;
            }
            // Resident memory every ~100 ms: the peak a hold drives it to.
            if (ticks++ % 6 == 0 && ProcessInfo.currentRss > rssPeak) {
              rssPeak = ProcessInfo.currentRss;
            }
          });
          final timings = _FrameTimes(budgetMicros: budget)..start();
          final started = DateTime.now();
          await body();
          // Until what it started has loaded: after a hold, how long the
          // cards on screen still wait for their posters.
          final released = DateTime.now();
          final end = DateTime.now().add(const Duration(seconds: 10));
          while (cache.pendingImageCount > 0 && DateTime.now().isBefore(end)) {
            await wait(const Duration(milliseconds: 16));
          }
          final ms = DateTime.now().difference(started).inMilliseconds;
          final settleMs = DateTime.now().difference(released).inMilliseconds;
          ticker.cancel();
          final t = timings.stop();
          return {
            '${name}_ms': ms,
            '${name}_settle_ms': settleMs,
            '${name}_rss_peak_mb': (rssPeak / (1 << 20)).round(),
            '${name}_live_peak': livePeak,
            '${name}_loads': cache.loads - loads,
            '${name}_downloads': imageDownloads - downloads,
            '${name}_pending_ms': pendingTicks * 16,
            '${name}_ui_p90_ms': t['ui_p90_ms'],
            '${name}_raster_p90_ms': t['raster_p90_ms'],
            '${name}_over_budget': t['over_budget'],
          };
        }

        final genre = (await container.read(genresProvider.future)).first;
        Future<Map<String, Object?>> route() async {
          final out = <String, Object?>{};
          if (tv) {
            out.addAll(await phase('home', keys.browseTvHome));
          } else {
            out.addAll(
              await phase('home_down', () => _scrollDown(tester, wait)),
            );
            out.addAll(
              await phase('home_back', () => _scrollBack(tester, wait)),
            );
          }
          router.push('${AppRoutes.home}/genre/${genre.id}', extra: genre);
          await wait(const Duration(seconds: 4));
          if (tv) {
            out.addAll(
              await phase('genre', () async {
                await keys.hold(LogicalKeyboardKey.arrowDown, repeats: 120);
                await keys.hold(LogicalKeyboardKey.arrowUp, repeats: 120);
              }),
            );
          } else {
            out.addAll(
              await phase(
                'genre_down',
                () => _scrollDown(tester, wait, steps: 40),
              ),
            );
            out.addAll(
              await phase(
                'genre_back',
                () => _scrollBack(tester, wait, steps: 40),
              ),
            );
          }
          // A title and back: the grid's posters are still there (P5).
          tv ? await keys.press(keys.ok) : await _openPoster(tester, 0);
          await wait(const Duration(seconds: 4));
          out.addAll(
            await phase('return', () async {
              tv ? await keys.press(LogicalKeyboardKey.escape) : router.pop();
              await wait(const Duration(milliseconds: 100));
            }),
          );
          router.pop();
          await wait(const Duration(seconds: 2));
          return out;
        }

        void setCap(int mb) {
          TvArtwork.debugCacheBytes = mb << 20;
          cache.maximumSizeBytes = mb << 20;
        }

        final appHoldWait = TvArtwork.holdWait;
        addTearDown(() {
          TvArtwork.debugCacheBytes = null;
          TvArtwork.holdWait = appHoldWait;
        });
        final holdWait = holdWaitMs < 0
            ? appHoldWait
            : Duration(milliseconds: holdWaitMs);
        final waits = [
          for (final w in holdWaits.split(','))
            if (w.trim().isNotEmpty) int.parse(w),
        ];
        void setHoldWait(int round) {
          if (waits.isNotEmpty) {
            TvArtwork.holdWait = Duration(
              milliseconds: waits[(round - 1) % waits.length],
            );
          } else if (ab == 'hold_wait') {
            TvArtwork.holdWait = round.isEven ? holdWait : Duration.zero;
          }
        }

        /// No artwork decoded or on disk, and time for what was loading to
        /// finish (it can't be cancelled).
        Future<void> coldStart() async {
          final end = DateTime.now().add(const Duration(seconds: 60));
          while (cache.pendingImageCount > 0 && DateTime.now().isBefore(end)) {
            await wait(const Duration(milliseconds: 200));
          }
          await tester.runAsync(appImageCache.emptyCache);
          cache
            ..clear()
            ..clearLiveImages();
          await wait(const Duration(seconds: 5));
        }

        final caps = [for (final c in imageCaches.split(',')) int.parse(c)];
        // Every image of the route on the disk, so the rounds compare
        // decoding, not the network.
        setCap(caps.first);
        await route();
        await wait(const Duration(seconds: 10));
        await sample('warm-up (${caps.first} MB)', gc: true);
        final appOffScreenWait = TvArtwork.offScreenWait;
        addTearDown(() async {
          TvArtwork.offScreenWait = appOffScreenWait;
          debugImageCacheFiles = null;
          debugImageFetches = null;
          await debugResetImageCache();
        });
        final configs = [
          for (final r in imageRounds.split(';'))
            if (r.trim().isNotEmpty)
              {
                for (final kv in r.split(','))
                  kv.split('=')[0].trim(): int.parse(kv.split('=')[1]),
              },
        ];
        Duration ms(int v) => Duration(milliseconds: v);
        final rounds = configs.isEmpty
            ? [
                for (final mb in caps) {'cap': mb},
              ]
            : configs;
        for (final (i, config) in rounds.indexed) {
          final mb = config['cap'] ?? 100;
          setCap(mb);
          setHoldWait(i + 1);
          if (configs.isNotEmpty) {
            TvArtwork.holdWait = ms(
              config['wait'] ?? appHoldWait.inMilliseconds,
            );
            TvArtwork.offScreenWait = ms(
              config['first'] ?? appOffScreenWait.inMilliseconds,
            );
            if (config['files'] != debugImageCacheFiles ||
                config['fetch'] != debugImageFetches) {
              debugImageCacheFiles = config['files'];
              debugImageFetches = config['fetch'];
              await tester.runAsync(debugResetImageCache);
            }
          }
          if (imagesCold || config['cold'] == 1) await coldStart();
          await wait(const Duration(seconds: 5));
          await sample('#${i + 1} cap $mb MB: set', gc: true);
          final row = await route();
          await wait(const Duration(seconds: 10));
          await sample('#${i + 1} cap $mb MB: browsed', gc: true);
          final s = samples.last;
          final android = s['android_mb'] as Map?;
          perf.add({
            'round': i + 1,
            'ab': configs.isNotEmpty
                ? [for (final e in config.entries) '${e.key}=${e.value}']
                      .join(',')
                : ab == 'hold_wait' || waits.isNotEmpty
                ? 'wait ${TvArtwork.holdWait.inMilliseconds} ms'
                : '$mb MB',
            'rss_mb': s['rss_mb'],
            'images_mb': s['images_mb'],
            'gfx_mb': ?android?['graphics'],
            'pss_mb': ?android?['total-pss'],
            ...row,
          });
          debugPrint('images #${i + 1}: ${perf.last}');
        }
      default:
        fail(
          'unknown MEMORY_SCENARIO "$scenario" '
          '(cycle, browse, long, perf, starts, images, download)',
        );
    }

    final classesAtEnd = await heap?.classes();
    final info = await readAppInfo();
    binding.reportData = {
      'memory': {
        'scenario': scenario,
        'device': info.device,
        'ui': tv ? 'tv' : (isDesktop ? 'desktop' : 'phone'),
        'version': info.version,
        'quality': quality,
        if (scenario == 'images')
          'image_caches': imageRounds.isEmpty ? imageCaches : imageRounds,
        if (localStream.isNotEmpty) 'stream': 'local',
        // Linux: glibc's arena limit, the runner's 2 unless the environment
        // set one (docs/MEMORY.md M2, fix 4).
        if (Platform.isLinux) ...{
          'arenas': Platform.environment['MALLOC_ARENA_MAX'] ?? '2 (runner)',
          'mmap_threshold':
              Platform.environment['MALLOC_MMAP_THRESHOLD_'] ?? 'glibc default',
        },
        'samples': samples,
        if (perf.isNotEmpty) 'perf': perf,
        if (classesAtStart != null && classesAtEnd != null)
          'classes': _grown(classesAtStart, classesAtEnd),
        // The app's own memory lines (MemoryLog, and what each trim after a
        // close gave back: FreedMemory).
        'log': [
          for (final e in EventLog.instance.recent)
            if (e.tag == 'memory') e.format(),
        ],
      },
    };
    // For a run without `flutter drive` (another machine over SSH): the
    // report as one line, for tool/memory_report.dart.
    stdout.writeln('MEMORY_JSON ${jsonEncode(binding.reportData!['memory'])}');
    heap?.dispose();
  });
}

/// The vertical list on screen (Home's, a genre grid's).
Finder get _vertical => find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

/// Down the page in [steps] drags, letting pages and artwork load, then
/// back to the top unless [back] is false.
Future<void> _scrollAll(
  WidgetTester tester,
  Future<void> Function(Duration) wait, {
  int steps = 15,
  bool back = true,
}) async {
  await _scrollDown(tester, wait, steps: steps);
  if (back) await _scrollBack(tester, wait, steps: steps);
}

Future<void> _scrollDown(
  WidgetTester tester,
  Future<void> Function(Duration) wait, {
  int steps = 15,
}) async {
  for (var i = 0; i < steps; i++) {
    await tester.drag(_vertical, const Offset(0, -600));
    await wait(const Duration(milliseconds: 700));
  }
}

/// Back up as many drags, quicker: over what has already loaded.
Future<void> _scrollBack(
  WidgetTester tester,
  Future<void> Function(Duration) wait, {
  int steps = 15,
}) async {
  for (var i = 0; i < steps; i++) {
    await tester.drag(_vertical, const Offset(0, 600));
    await wait(const Duration(milliseconds: 300));
  }
}

/// Opens the [i]th poster on screen.
Future<void> _openPoster(WidgetTester tester, int i) async {
  final posters = find.byType(PosterCard).hitTestable();
  final count = posters.evaluate().length;
  if (count == 0) fail('no poster on screen to open');
  await tester.tap(posters.at(i % count));
}

/// The remote, for the TV UI (as in tv_perf_test.dart).
class _Keys {
  _Keys(this.wait);

  final Future<void> Function(Duration) wait;

  /// OK: Select on the TV, Enter on a desktop dry run.
  LogicalKeyboardKey get ok =>
      isAndroid ? LogicalKeyboardKey.select : LogicalKeyboardKey.enter;

  /// Profile builds drop the keys' debug names, which
  /// `simulateKeyDownEvent` needs to find the physical key itself.
  static PhysicalKeyboardKey _physical(LogicalKeyboardKey key) => switch (key) {
    LogicalKeyboardKey.arrowUp => PhysicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown => PhysicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft => PhysicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight => PhysicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.select => PhysicalKeyboardKey.select,
    LogicalKeyboardKey.enter => PhysicalKeyboardKey.enter,
    LogicalKeyboardKey.escape => PhysicalKeyboardKey.escape,
    _ => throw ArgumentError('No physical key for $key'),
  };

  Future<void> press(LogicalKeyboardKey key, {int times = 1}) async {
    for (var i = 0; i < times; i++) {
      await simulateKeyDownEvent(key, physicalKey: _physical(key));
      await simulateKeyUpEvent(key, physicalKey: _physical(key));
      await wait(const Duration(milliseconds: 350));
    }
  }

  /// A held arrow: the key repeats every 50 ms, as on a remote.
  Future<void> hold(LogicalKeyboardKey key, {int repeats = 40}) async {
    await simulateKeyDownEvent(key, physicalKey: _physical(key));
    await wait(const Duration(milliseconds: 400));
    for (var i = 0; i < repeats; i++) {
      await simulateKeyRepeatEvent(key, physicalKey: _physical(key));
      await wait(const Duration(milliseconds: 50));
    }
    await simulateKeyUpEvent(key, physicalKey: _physical(key));
    await wait(const Duration(milliseconds: 600));
  }

  /// Down through Home, along every third row, and back up.
  Future<void> browseTvHome() async {
    for (var row = 0; row < 12; row++) {
      await press(LogicalKeyboardKey.arrowDown);
      if (row % 3 == 1) {
        await hold(LogicalKeyboardKey.arrowRight);
        await hold(LogicalKeyboardKey.arrowLeft);
      }
    }
    await press(LogicalKeyboardKey.arrowUp, times: 14);
  }
}

/// The Dart heap, through the app's own VM service (profile and debug
/// builds). `null` where there is none.
class _DartHeap {
  _DartHeap(this._service, this._isolate);

  final vm.VmService _service;
  final String _isolate;

  static Future<_DartHeap?> connect() async {
    try {
      final info = await developer.Service.getInfo();
      final uri = info.serverWebSocketUri;
      final id = developer.Service.getIsolateId(Isolate.current);
      if (uri == null || id == null) return null;
      return _DartHeap(await vmServiceConnectUri(uri.toString()), id);
    } on Object catch (e) {
      debugPrint('memory: no VM service ($e), so no Dart heap numbers');
      return null;
    }
  }

  /// Used and reserved heap, and the native memory Dart objects hold
  /// (images, buffers), in MB. [gc] collects garbage first.
  Future<Map<String, Object?>> read({bool gc = false}) async {
    try {
      if (gc) await _service.getAllocationProfile(_isolate, gc: true);
      final usage = await _service.getMemoryUsage(_isolate);
      int mb(int? bytes) => ((bytes ?? 0) / (1 << 20)).round();
      return {
        'heap_mb': mb(usage.heapUsage),
        'heap_capacity_mb': mb(usage.heapCapacity),
        'external_mb': mb(usage.externalUsage),
      };
    } on Object {
      return const {};
    }
  }

  /// Every Dart class with live instances, after a GC: by name (library
  /// and class), its instance count and bytes.
  Future<Map<String, ({int count, int bytes})>?> classes() async {
    try {
      final profile = await _service.getAllocationProfile(_isolate, gc: true);
      final out = <String, ({int count, int bytes})>{};
      for (final m in profile.members ?? const <vm.ClassHeapStats>[]) {
        final name = m.classRef?.name;
        if (name == null || (m.instancesCurrent ?? 0) == 0) continue;
        final lib = m.classRef?.library?.uri ?? '';
        final key = lib.isEmpty ? name : '$name ($lib)';
        final was = out[key];
        out[key] = (
          count: (was?.count ?? 0) + (m.instancesCurrent ?? 0),
          bytes: (was?.bytes ?? 0) + (m.bytesCurrent ?? 0),
        );
      }
      return out;
    } on Object {
      return null;
    }
  }

  void dispose() => _service.dispose();
}

/// The [top] classes that grew most in bytes from [start] to [end].
List<Map<String, Object>> _grown(
  Map<String, ({int count, int bytes})> start,
  Map<String, ({int count, int bytes})> end, {
  int top = 20,
}) {
  final rows = [
    for (final MapEntry(:key, :value) in end.entries)
      (
        name: key,
        count: value.count - (start[key]?.count ?? 0),
        bytes: value.bytes - (start[key]?.bytes ?? 0),
        countEnd: value.count,
      ),
  ]..sort((a, b) => b.bytes.compareTo(a.bytes));
  return [
    for (final r in rows.take(top))
      {
        'class': r.name,
        'instances_grown': r.count,
        'instances': r.countEnd,
        'kb_grown': (r.bytes / 1024).round(),
      },
  ];
}

/// Flutter's frame timings while they're collected ([start] to [stop]):
/// the UI and raster threads' time per frame, in ms, as percentiles, the
/// frames over 16.7 ms (60 Hz) on the raster thread, and the share of
/// frames over [budgetMicros] on either thread (%).
class _FrameTimes {
  _FrameTimes({this.budgetMicros = 16667});

  final int budgetMicros;
  final _build = <int>[];
  final _raster = <int>[];

  void _add(List<FrameTiming> timings) {
    for (final t in timings) {
      _build.add(t.buildDuration.inMicroseconds);
      _raster.add(t.rasterDuration.inMicroseconds);
    }
  }

  void start() => SchedulerBinding.instance.addTimingsCallback(_add);

  Map<String, Object?> stop() {
    SchedulerBinding.instance.removeTimingsCallback(_add);
    if (_raster.isEmpty) return const {};
    double at(List<int> sorted, double q) =>
        (sorted[((sorted.length - 1) * q).round()] / 100).round() / 10;
    final build = [..._build]..sort();
    final raster = [..._raster]..sort();
    return {
      'frames': raster.length,
      'ui_p90_ms': at(build, .9),
      'raster_p50_ms': at(raster, .5),
      'raster_p90_ms': at(raster, .9),
      'raster_p99_ms': at(raster, .99),
      'raster_over_16ms': raster.where((us) => us > 16667).length,
      'over_budget':
          (1000 *
                  [
                    for (var i = 0; i < _raster.length; i++)
                      if (_build[i] > budgetMicros || _raster[i] > budgetMicros)
                        i,
                  ].length /
                  _raster.length)
              .round() /
          10,
    };
  }
}

/// The test's binding, with an image cache that counts its loads.
class _Binding extends IntegrationTestWidgetsFlutterBinding {
  @override
  ImageCache createImageCache() => _CountingCache();
}

/// Flutter's image cache, counting every image it had to load: one it held
/// no copy of, neither cached nor on screen.
class _CountingCache extends ImageCache {
  int loads = 0;

  @override
  ImageStreamCompleter? putIfAbsent(
    Object key,
    ImageStreamCompleter Function() loader, {
    ImageErrorListener? onError,
  }) => super.putIfAbsent(key, () {
    loads++;
    return loader();
  }, onError: onError);
}

/// glibc's allocator (Linux), through FFI: `null` elsewhere (Android has
/// its own allocator, Windows no glibc).
class _Glibc {
  _Glibc._(this._info, this._trim);

  static final _Glibc? instance = () {
    if (!Platform.isLinux) return null;
    try {
      final lib = ffi.DynamicLibrary.process();
      return _Glibc._(
        lib.lookupFunction<_MallInfo2 Function(), _MallInfo2 Function()>(
          'mallinfo2',
        ),
        lib.lookupFunction<ffi.Int Function(ffi.Size), int Function(int)>(
          'malloc_trim',
        ),
      );
    } on Object catch (e) {
      debugPrint('memory: no glibc allocator numbers ($e)');
      return null;
    }
  }();

  final _MallInfo2 Function() _info;
  final int Function(int) _trim;

  /// In MB, over every arena: what the app's native code holds now
  /// (`malloc_used`), and the freed memory glibc keeps for reuse instead of
  /// giving it back (`malloc_free`). Freed memory counts in RSS only where
  /// its pages were touched, so this is the most trimming can return.
  Map<String, Object?> read() {
    final i = _info();
    int mb(int bytes) => (bytes / (1 << 20)).round();
    return {
      'malloc_used_mb': mb(i.uordblks + i.hblkhd),
      'malloc_free_mb': mb(i.fordblks),
    };
  }

  void trim() => _trim(0);
}

/// `struct mallinfo2` (glibc 2.33+): every field a `size_t`.
final class _MallInfo2 extends ffi.Struct {
  @ffi.Size()
  external int arena;
  @ffi.Size()
  external int ordblks;
  @ffi.Size()
  external int smblks;
  @ffi.Size()
  external int hblks;
  @ffi.Size()
  external int hblkhd;
  @ffi.Size()
  external int usmblks;
  @ffi.Size()
  external int fsmblks;
  @ffi.Size()
  external int uordblks;
  @ffi.Size()
  external int fordblks;
  @ffi.Size()
  external int keepcost;
}

/// MEMORY_STREAM: the title's 4K stream from this machine, and no waiting
/// on the API for the rest of what the player asks before it opens.
class _LocalStream extends MediaRepository {
  _LocalStream(super.api);

  @override
  Future<List<VideoSource>> streams(String id, {bool fresh = false}) async => [
    const VideoSource(
      url: localStream,
      name: 'mp4-4k',
      resolution: '2160p',
      container: 'mp4',
    ),
  ];

  @override
  Future<MediaDetails?> details(String id) async => null;

  @override
  Future<List<SubtitleTrack>> subtitles(String id) async => const [];

  @override
  Future<SeekPreview?> seekPreview(String id) async => null;
}
