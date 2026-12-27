// A download while Cinemana can't be reached (docs/OFFLINE.md §4.8): the real
// background_downloader and the live CDN, on a network where Cinemana goes
// silent and comes back. A 720p episode (~270 MB, ~4 min), in a temporary
// folder.
//
// 1. Silent in the middle: the download waits for a connection, its bytes
//    kept. Back: it continues from them by itself and its file verifies.
// 2. Opened again without Cinemana, the image cache emptied: its poster is
//    there (a PNG in $SCREENSHOT_DIR, default build/screenshots).
//
//   fvm flutter build linux --debug -t integration_test/downloads_away_test.dart
//   tool/no_cinemana.sh build/linux/x64/debug/bundle/cinemakom
//
// Needs pasta (package passt). Stop the window once it says "All tests
// passed" (or Ctrl+C).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/network/reachability_providers.dart';
import 'package:cinemakom/core/platform/app_dirs.dart';
import 'package:cinemakom/core/storage/database.dart';
import 'package:cinemakom/core/storage/image_cache.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/core/storage/saved_posters.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/data/repositories/media_repository.dart';
import 'package:cinemakom/main.dart' show noRetry;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart'
    show RawImage, SizedBox, UniqueKey;
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../test/helpers/fake_downloader.dart';

const _id = '4328'; // Friends S1E1 (the series' own record)
final _pilot = Episode(id: _id, season: 1, episode: 1);

void _network(String word) {
  debugPrint('[away] network $word');
  File(Platform.environment['NET_CONTROL']!).writeAsStringSync(word);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  MediaKit.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('waits, continues, and keeps its poster', (tester) async {
    await tester.runAsync(initAppDirs);
    final dir = Directory.systemTemp.createTempSync('cinemakom-away');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view
      ..physicalSize = const ui.Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<ProviderContainer> open({FakeDownloader? engine}) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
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
            if (engine != null) downloaderProvider.overrideWithValue(engine),
          ],
          child: const CinemakomApp(),
        ),
      );
      return ProviderScope.containerOf(
        tester.element(find.byType(CinemakomApp)),
      );
    }

    var container = await open();
    var repo = container.read(downloadsRepositoryProvider);
    Download? row;
    final clock = Stopwatch()..start();
    Future<void> until(
      String what,
      bool Function() done, {
      int seconds = 30,
    }) async {
      clock.reset();
      while (!done()) {
        if (clock.elapsed.inSeconds > seconds) {
          for (final e in EventLog.instance.recent.where(
            (e) => e.tag == 'downloads' || e.tag == 'net',
          )) {
            debugPrint('log ${e.at} ${e.tag} ${e.message}');
          }
          fail('Timed out waiting for $what');
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump();
        row = await tester.runAsync<Download?>(() => repo.get(_id));
      }
      debugPrint('[away] $what after ${clock.elapsedMilliseconds} ms');
    }

    Reach reach() => container.read(reachProvider);
    await until(
      'Cinemana reachable',
      () => reach().state == ReachState.reachable,
    );

    final series = (await tester.runAsync<MediaItem>(
      () async =>
          (await container.read(mediaRepositoryProvider).details(_id))!.item,
    ))!;
    final choice = (await tester.runAsync(() => repo.choices(_id)))!
        .firstWhere((c) => c.source.label == '720p');
    var fraction = 0.0;
    final progress = repo.watchProgress().listen(
      (m) => fraction = m[_id]?.fraction ?? fraction,
    );
    addTearDown(progress.cancel);
    await tester.runAsync(
      () => repo.download(
        series,
        episode: _pilot,
        source: choice.source,
        bytes: choice.bytes,
      ),
    );
    await until('20%', () => fraction > 0.2, seconds: 120);

    _network('silent');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 10)),
    );
    await tester.pump();
    row = await tester.runAsync<Download?>(() => repo.get(_id));
    expect(row!.status, DownloadStatus.running, reason: 'left to the engine');
    // The engine's own retries, then the 90 s watch
    await until('waiting', () => row!.isWaitingForConnection, seconds: 300);
    await until('Cinemana known to be away', () => reach().isAway);
    final saved = row!.downloadedBytes;
    debugPrint('[away] saved $saved of ${row!.totalBytes}');
    expect(saved, greaterThan(0));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(minutes: 1)),
    );

    _network('back');
    fraction = 0;
    await until('Cinemana back', () => !reach().isAway, seconds: 70);
    await until('running', () => row!.status == DownloadStatus.running);
    expect(row!.startedOver, isFalse);
    expect(row!.downloadedBytes, greaterThanOrEqualTo(saved));
    await until(
      'complete',
      () => row!.status == DownloadStatus.complete,
      seconds: 300,
    );
    expect(row!.checked, DownloadCheck.verified);

    // The poster was saved with it
    final posters = container.read(savedPostersProvider);
    final poster = await tester.runAsync(() => posters.find(row!.posterUrl!));
    debugPrint('[away] poster ${await poster!.length()} bytes ${poster.path}');

    _network('silent');
    await until('the network changed', () {
      return !File(Platform.environment['NET_CONTROL']!).existsSync();
    });
    await tester.runAsync(() => appImageCache.emptyCache());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(const SizedBox());
    container = await open(engine: FakeDownloader(root: dir.path));
    repo = container.read(downloadsRepositoryProvider);
    await until('away, opened again', () => reach().isAway);
    await until('its poster drawn', () {
      final images = find.byType(RawImage).evaluate();
      return images.any((e) => (e.widget as RawImage).image != null);
    });
    final view = tester.binding.renderViews.first;
    final png = await tester.runAsync(() async {
      final image = await (view.debugLayer! as OffsetLayer).toImage(
        ui.Offset.zero & view.size,
      );
      return image.toByteData(format: ui.ImageByteFormat.png);
    });
    File(
        '${Platform.environment['SCREENSHOT_DIR'] ?? 'build/screenshots'}/away-poster.png',
      )
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  }, timeout: const Timeout(Duration(minutes: 20)));
}
