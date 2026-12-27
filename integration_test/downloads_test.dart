// Downloads end to end (PLAN.md Phase 6): the real background_downloader,
// the live CDN and the real player. A short episode at 240p (about 40 MB):
// download, pause, resume with a fresh URL, finish, play from disk, delete.
// --dart-define=CINEMAKOM_DOWNLOAD_RANGES=4 runs it in ranges (F4).
//
//   fvm flutter test integration_test/downloads_test.dart -d linux
//
// The database is in memory and files go to a temporary folder, so the
// owner's real downloads and history are untouched.
import 'dart:io';

import 'package:background_downloader/background_downloader.dart'
    show Config, FileDownloader;
import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/downloads/downloader.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/database.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/playback_request.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/features/player/player_controller.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:cinemakom/features/player/player_state.dart';
import 'package:cinemakom/main.dart' show noRetry;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path/path.dart' as p;

/// Friends, Season 1 Episode 1 (the series' own record).
const friends = MediaItem(
  id: '4328',
  title: LocalizedText(en: 'Friends'),
  kind: VideoKind.series,
);
final pilot = Episode(id: '4328', season: 1, episode: 1);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // The Android APK has no mpv: it plays with ExoPlayer.
  if (!Platform.isAndroid) MediaKit.ensureInitialized();

  /// Re-reads the download row (set by the test).
  Future<void> Function()? refresh;

  Future<void> until(
    WidgetTester tester,
    String what,
    bool Function() done, {
    int seconds = 30,
  }) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (!done()) {
      if (DateTime.now().isAfter(end)) {
        // A profile build on a device doesn't print the activity log: show
        // the downloads' last lines, the app's own account of what happened
        for (final e
            in EventLog.instance.recent
                .where((e) => e.tag == 'downloads')
                .toList()
                .reversed
                .take(40)
                .toList()
                .reversed) {
          debugPrint(
            'log ${e.at.toIso8601String().substring(11, 23)} ${e.message}',
          );
        }
        fail('Timed out waiting for $what');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await refresh?.call();
    }
  }

  testWidgets('download, pause, resume, play offline, delete', (tester) async {
    final dir = Directory.systemTemp.createTempSync('cinemakom-dl');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [
          preferenceStoreProvider.overrideWith(
            (ref) => MemoryPreferenceStore({PreferenceKeys.language: 'en'}),
          ),
          appDatabaseProvider.overrideWithValue(db),
          libraryRepositoryProvider.overrideWithValue(
            MemoryLibraryRepository(),
          ),
          downloadRootProvider.overrideWithValue(
            () async => (baseDirectory: 'root', directory: dir.path),
          ),
        ],
        child: const CinemakomApp(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CinemakomApp)),
    );
    final repo = container.read(downloadsRepositoryProvider);
    // Polled on the real event loop: drift's watch streams don't run in the
    // test's zone.
    Download? row;
    var fraction = 0.0;
    final progress = repo.watchProgress().listen(
      (m) => fraction = m[pilot.id]?.fraction ?? fraction,
    );
    addTearDown(progress.cancel);
    refresh = () async {
      row = await tester.runAsync<Download?>(() => repo.get(pilot.id));
    };
    await until(
      tester,
      'startup',
      () => find.text('Home').evaluate().isNotEmpty,
    );

    // Sizes from the CDN, then the lowest quality.
    final choices = (await tester.runAsync(() => repo.choices(pilot.id)))!;
    debugPrint(
      'choices: ${[for (final c in choices) '${c.source.label} ${c.bytes}']}',
    );
    expect(choices.every((c) => (c.bytes ?? 0) > 1000000), isTrue);
    final low = choices.last;
    await tester.runAsync(
      () => repo.download(
        friends,
        episode: pilot,
        source: low.source,
        bytes: low.bytes,
      ),
    );
    await until(tester, 'the row', () => row != null);
    expect(row?.subtitles.map((s) => s.language), containsAll(['ar', 'en']));

    await until(tester, 'progress', () => fraction > 0.1, seconds: 60);
    await tester.runAsync(() => repo.pause(pilot.id));
    await until(tester, 'paused', () => row?.status == DownloadStatus.paused);
    final pausedAt = fraction;
    final savedAtPause = row!.downloadedBytes;
    debugPrint('paused at $pausedAt ($savedAtPause bytes saved)');
    expect(savedAtPause, greaterThan(0));

    fraction = -1;
    // When the bar first reached 100% against when the engine said
    // complete: in ranges, the join's time when the finished ranges count
    // as all their bytes (patch K, docs/DOWNLOADS.md §13.17); 0 without it,
    // as on one connection, where the last byte is the end
    DateTime? fullAt, completeAt;
    // In ranges the join renames range 0 to the video's name at its end: the
    // file not there yet when the bar is full is 100% shown during the join
    final dest = File(p.join(row!.directory, row!.fileName));
    bool? joinedAtFull;
    // The fastest speed the engine reported against the download's average:
    // an update sent off the usual 500 ms beat (patch K's) made speeds of
    // hundreds of MB/s on the TV (docs/DOWNLOADS.md §13.18)
    var topSpeed = 0.0;
    final resumedAt = DateTime.now();
    final bytesAtResume = row!.downloadedBytes;
    final finishWatch = container.read(downloaderProvider).events.listen((e) {
      if (completeAt != null || e.taskId != pilot.id) return;
      if (e is DownloaderProgress && (e.bytesPerSecond ?? 0) > topSpeed) {
        topSpeed = e.bytesPerSecond!;
      }
      if (e is DownloaderProgress && e.fraction >= 1) {
        if (fullAt == null) {
          fullAt = DateTime.now();
          joinedAtFull = dest.existsSync();
        }
      } else if (e is DownloaderStatus && e.state == DownloaderState.complete) {
        completeAt = DateTime.now();
      }
    });
    addTearDown(finishWatch.cancel);
    await tester.runAsync(() => repo.resume(pilot.id));
    // It continues from the partial file: progress never starts over.
    await until(tester, 'progress after resuming', () => fraction >= 0);
    expect(fraction, greaterThanOrEqualTo(pausedAt * 0.95));
    await until(
      tester,
      'complete (at $fraction, ${row?.status})',
      () => row?.status == DownloadStatus.complete,
      seconds: 300,
    );
    debugPrint(
      'the bar at 100% '
      '${fullAt == null ? 'never' : '${completeAt!.difference(fullAt!).inMilliseconds} ms'}'
      ' before complete, the file ${joinedAtFull == true ? 'joined' : 'not joined'} yet',
    );
    expect(fullAt, isNotNull, reason: 'the bar reaches 100%');
    final average =
        (low.bytes! - bytesAtResume) /
        (completeAt!.difference(resumedAt).inMicroseconds / 1e6);
    debugPrint(
      'speed: top ${(topSpeed / 1e6).toStringAsFixed(1)} MB/s, '
      'average ${(average / 1e6).toStringAsFixed(1)} MB/s',
    );
    expect(topSpeed, lessThan(average * 3), reason: 'no made-up speed');
    if (downloadRanges > 1) {
      expect(joinedAtFull, isFalse, reason: '100% shown before the join');
    }
    final file = File(p.join(row!.directory, row!.fileName));
    expect(file.lengthSync(), low.bytes);
    for (final s in row!.subtitles) {
      expect(File(p.join(row!.directory, s.fileName)).existsSync(), isTrue);
    }

    // Plays from disk.
    container
        .read(routerProvider)
        .push(
          '/watch/${pilot.id}',
          extra: PlaybackRequest(item: friends, episode: pilot),
        );
    await until(
      tester,
      'the player',
      () => find.byType(PlayerScreen).evaluate().isNotEmpty,
    );
    final request = tester.widget<PlayerScreen>(find.byType(PlayerScreen));
    final controller = container.read(
      playerControllerProvider(request.request).notifier,
    );
    await until(
      tester,
      'offline playback',
      () =>
          controller.state.phase == PlayerPhase.ready &&
          controller.position.value > const Duration(seconds: 3),
    );
    expect(controller.state.quality!.url, startsWith('file://'));
    expect(controller.state.subtitles, isNotEmpty);
    container.read(routerProvider).pop();
    await until(
      tester,
      'leaving the player',
      () => find.byType(PlayerScreen).evaluate().isEmpty,
    );

    // Deleting the finished file outside the app marks it missing (§9).
    var missing = <String>{};
    final missingSub = repo.watchMissing().listen((m) => missing = m);
    addTearDown(missingSub.cancel);
    file.deleteSync();
    await tester.runAsync(() => repo.reconcile(force: true));
    await until(tester, 'missing detected', () => missing.contains(pilot.id));
    expect(await tester.runAsync(() => repo.playable(pilot.id)), isNull);

    await tester.runAsync(() => repo.delete(pilot.id));
    await until(tester, 'the row gone', () => row == null);

    // Deleting during a download leaves no `.partial` temp files behind (§9).
    await tester.runAsync(
      () => repo.download(
        friends,
        episode: pilot,
        source: low.source,
        bytes: low.bytes,
      ),
    );
    fraction = 0;
    await until(
      tester,
      'second download running',
      () => fraction > 0.05,
      seconds: 60,
    );
    await tester.runAsync(() => repo.delete(pilot.id));
    await until(tester, 'second row gone', () => row == null);
    final partialDir = Directory(p.join(dir.path, '.partial'));
    final strays = partialDir.existsSync()
        ? partialDir
              .listSync()
              .whereType<File>()
              .where(
                (f) => p
                    .basename(f.path)
                    .startsWith('com.bbflight.background_downloader'),
              )
              .toList()
        : const <File>[];
    expect(strays, isEmpty);

    // Two downloads with one name at once (a dubbed and a subtitled release
    // of one series): each gets its own file, and deleting one keeps the
    // other. A file only appears when it finishes, so only the rows can
    // tell the names apart.
    const twin = MediaItem(
      id: 'twin-4328',
      title: LocalizedText(en: 'Friends'),
      kind: VideoKind.series,
    );
    final twinPilot = Episode(id: 'twin-4328', season: 1, episode: 1);
    Download? twinRow;
    Future<void> both() async {
      row = await tester.runAsync<Download?>(() => repo.get(pilot.id));
      twinRow = await tester.runAsync<Download?>(() => repo.get(twinPilot.id));
    }

    refresh = both;
    for (final (item, episode) in [(friends, pilot), (twin, twinPilot)]) {
      await tester.runAsync(
        () => repo.download(
          item,
          episode: episode,
          source: low.source,
          bytes: low.bytes,
        ),
      );
    }
    await until(
      tester,
      'both complete (${row?.status}, ${twinRow?.status})',
      () =>
          row?.status == DownloadStatus.complete &&
          twinRow?.status == DownloadStatus.complete,
      seconds: 300,
    );
    final one = File(p.join(row!.directory, row!.fileName));
    final other = File(p.join(twinRow!.directory, twinRow!.fileName));
    debugPrint('twins: ${one.path} and ${other.path}');
    expect(one.path, isNot(other.path));
    expect(one.lengthSync(), low.bytes);
    expect(other.lengthSync(), low.bytes);
    await tester.runAsync(() => repo.delete(twinPilot.id));
    await until(tester, 'the twin gone', () => twinRow == null);
    expect(other.existsSync(), isFalse);
    expect(one.lengthSync(), low.bytes, reason: 'the other file stays');
    await tester.runAsync(() => repo.delete(pilot.id));
    await until(tester, 'the pilot gone', () => row == null);

    // The connection dies for good part way: the engine retries on its
    // own, each run reporting 0% first. The saved bytes must hold. Then
    // Pause and Retry: a fresh link fetched outside the queue, and the
    // download finishes with the real engine.
    refresh = () async {
      row = await tester.runAsync<Download?>(() => repo.get(pilot.id));
    };
    await tester.runAsync(
      () => repo.download(
        friends,
        episode: pilot,
        source: low.source,
        bytes: low.bytes,
      ),
    );
    fraction = 0;
    await until(tester, 'progress', () => fraction > 0.1, seconds: 60);
    await tester.runAsync(() => repo.pause(pilot.id));
    await until(tester, 'paused', () => row?.status == DownloadStatus.paused);
    final saved = row!.downloadedBytes;
    // A proxy nothing answers: every connection dies, whatever the URL (a
    // refused URL no longer does: the engine gets a fresh one before every
    // run, docs/DOWNLOADS.md rule 16).
    Future<void> deadConnections() => tester.runAsync(
      () => FileDownloader().configure(
        globalConfig: [(Config.proxy, ('127.0.0.1', 1))],
      ),
    );
    Future<void> liveConnections() => tester.runAsync(
      () => FileDownloader().configure(globalConfig: [(Config.proxy, false)]),
    );

    // Resumed while the connection is dead, then it comes back: the
    // engine's own retry continues from the saved bytes and never starts
    // the file over (third_party/README.md, patch G). The engine's own
    // progress, which the repository doesn't smooth: once bytes flow, none
    // is below what was saved.
    final engineFractions = <double>[];
    final engineEvents = container.read(downloaderProvider).events.listen((e) {
      if (e is DownloaderProgress && e.taskId == pilot.id && e.fraction > 0) {
        engineFractions.add(e.fraction);
      }
    });
    addTearDown(engineEvents.cancel);
    await deadConnections();
    await tester.runAsync(() => repo.resume(pilot.id));
    // The first try fails at once, the engine's next comes 2 s later
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    engineFractions.clear();
    await liveConnections();
    final savedFraction = saved / row!.totalBytes!;
    await until(
      tester,
      'the engine continuing after its retry',
      () => engineFractions.any((f) => f > savedFraction + 0.02),
      seconds: 60,
    );
    final lowestAfter = engineFractions.reduce((a, b) => a < b ? a : b);
    debugPrint(
      'engine retry: lowest ${(lowestAfter * 100).toStringAsFixed(1)}% '
      'after ${(savedFraction * 100).toStringAsFixed(1)}% saved',
    );
    expect(
      lowestAfter,
      greaterThanOrEqualTo(savedFraction * 0.99),
      reason: 'the retry continued from the saved bytes',
    );
    await tester.runAsync(() => repo.pause(pilot.id));
    await until(tester, 'paused after the retry', () {
      return row?.status == DownloadStatus.paused;
    });
    final saved2 = row!.downloadedBytes;
    await deadConnections();
    // Resume as the app does: the probe (not through the proxy) finds the
    // file, then every engine connection dies
    await tester.runAsync(() => repo.resume(pilot.id));
    // The engine's first retries come 2 s and 4 s apart.
    final watchUntil = DateTime.now().add(const Duration(seconds: 8));
    var lowest = saved2;
    while (DateTime.now().isBefore(watchUntil)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await refresh!();
      if (row!.downloadedBytes < lowest) lowest = row!.downloadedBytes;
    }
    debugPrint('while retrying: ${row?.status}, lowest $lowest of $saved2');
    expect(lowest, saved2, reason: 'the saved bytes held');

    await tester.runAsync(() => repo.pause(pilot.id));
    await until(tester, 'paused again', () {
      return row?.status == DownloadStatus.paused;
    });
    await liveConnections();
    final outcome = await tester.runAsync(() => repo.resume(pilot.id));
    debugPrint('Retry: $outcome');
    // The pause came between two tries, which the engine can't pause: the
    // bytes saved must still be there (docs/DOWNLOADS.md §2, decision 15)
    expect(
      outcome,
      isA<ResumeStarted>().having((o) => o.startedOver, 'startedOver', false),
    );
    await until(
      tester,
      'complete after Retry (${row?.status})',
      () => row?.status == DownloadStatus.complete,
      seconds: 300,
    );
    expect(File(p.join(row!.directory, row!.fileName)).lengthSync(), low.bytes);
    await tester.runAsync(() => repo.delete(pilot.id));
    await until(tester, 'cleaned up', () => row == null);
  });
}
