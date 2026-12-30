import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinemakom/tv/tv_app.dart';
import 'package:cinemakom/tv/tv_router.dart';

import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/platform/platform_info.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';

import '../fixture.dart';
import '../helpers/app_harness.dart';
import '../helpers/made_up_episodes.dart';
import '../helpers/fake_downloader.dart';
import '../repositories/fake_api_client.dart';
import 'reachability.dart';
import 'tv_driver.dart';

// Details, the episodes split and the download panels on TV (docs/TV.md
// TV-3), on fixture data. The series is the fixture's (id 4328) with its
// episodes made up from the fixture's own episode format.

final _exits = <String>[];

/// Lets the downloads' real file work finish, then settles (as the phone's
/// download tests do).
Future<void> _io(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Every quality is 2 GB; subtitles answer with a tiny SRT.
final _downloadRoutes = [
  FakeApiClient.path('size:', (ApiRequest r) => 2 * 1024 * 1024 * 1024),
  FakeApiClient.path('https://cnth2', '1\n00:00:01,000 --> 00:00:02,000\nHi\n'),
];

/// [madeUpEpisodes]' episode [n] of season [season], 10 of its 22 minutes left;
/// the later in the season, the later it was watched.
WatchProgress _watched(int season, int n) => WatchProgress(
  videoId: '${season * 1000 + n}',
  seriesId: '4328',
  season: season,
  episode: n,
  position: const Duration(minutes: 12),
  duration: const Duration(minutes: 22),
  updatedAt: DateTime(2026, 12, season, n),
  title: const LocalizedText(en: 'Friends'),
  kind: VideoKind.series,
);

Future<TvDriver> _pumpDetails(
  WidgetTester tester, {
  String id = '4328',
  List<Object?>? episodes,
  FakeDownloader? downloader,
  int? freeSpace,
  MemoryLibraryRepository? library,
  String? trailer,
}) async {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') _exits.add('exit');
      return null;
    },
  );
  _exits.clear();
  await tester.pumpWidget(const SizedBox());
  await pumpApp(
    tester,
    tv: true,
    downloader: downloader,
    freeSpace: freeSpace,
    library: library,
    api: fixtureApi([
      ..._downloadRoutes,
      if (episodes != null) FakeApiClient.path('videoSeason/', episodes),
      if (trailer != null)
        FakeApiClient.path('allVideoInfo/', {
          ...fixture('video_info_movie')! as Map,
          'trailer': trailer,
        }),
    ]),
  );
  ProviderScope.containerOf(tester.element(find.byType(TvApp)))
      .read(tvRouterProvider)
      .push('/home/title/$id');
  await tester.pumpAndSettle();
  return TvDriver(tester);
}

void main() {
  testWidgets('Details opens on Play; the split: seasons, episodes, and Down '
      'keeps the download column (§7.4)', (tester) async {
    final tv = await _pumpDetails(tester, episodes: madeUpEpisodes(3, 8));
    expect(tv.focused, 'Play');
    await tv.down();
    expect(tv.focused, 'Season 1');
    await tv.down(); // moving onto a season shows its episodes
    expect(tv.focused, 'Season 2');
    await tv.right();
    // Row 0 is Download season; the episodes start at row 1.
    expect(tv.focusPath, '1/1/1:3');
    expect(tv.focused, startsWith('Episode 1'));
    await tv.up();
    expect(tv.focused, 'Download season 2');
    await tv.down();
    await tv.right();
    expect(tv.focused, 'Download episode, Episode 1');
    await tv.down();
    expect(tv.focused, 'Download episode, Episode 2');
    await tv.down();
    expect(tv.focused, 'Download episode, Episode 3');
    await tv.left();
    expect(tv.focused, startsWith('Episode 3'));
    await tv.left(); // back to the selected season
    expect(tv.focused, 'Season 2');
    await tv.right(); // the episodes column remembers
    expect(tv.focused, startsWith('Episode 3'));
  });

  testWidgets('Download episode 3 of season 2, pause, resume, cancel it, '
      'focus on the same button throughout', (tester) async {
    final downloader = FakeDownloader();
    final tv = await _pumpDetails(
      tester,
      episodes: madeUpEpisodes(3, 8),
      downloader: downloader,
    );
    await tv.down();
    await tv.down();
    await tv.right();
    await tv.right();
    await tv.down();
    await tv.down();
    expect(tv.focused, 'Download episode, Episode 3');
    final button = tv.focusPath;

    await tv.ok(); // the quality panel, on the preferred quality
    expect(find.text('DOWNLOAD'), findsOneWidget);
    expect(tv.focused, '1080p, 2.0 GB');
    await tv.ok();
    await _io(tester);
    expect(downloader.enqueued.single.taskId, '2003');
    expect(tv.focusPath, button);
    expect(tv.focused, 'Episode 3, Waiting');

    await tv.ok(); // its menu: Pause
    await tv.ok();
    await _io(tester);
    expect(downloader.paused, ['2003']);
    expect(tv.focusPath, button);
    expect(tv.focused, 'Episode 3, Paused');

    await tv.ok(); // Resume
    expect(tv.focused, 'Resume');
    await tv.ok();
    await _io(tester);
    expect(downloader.resumed.single.$1, '2003');
    expect(tv.focusPath, button);

    await tv.ok();
    await tv.down();
    expect(tv.focused, 'Cancel download');
    await tv.ok(); // it asks first, on the safe answer
    expect(tv.focused, 'Keep downloading');
    await tv.down();
    await tv.ok();
    await _io(tester);
    expect(downloader.canceled, ['2003']);
    expect(tv.focusPath, button);
    expect(tv.focused, 'Download episode, Episode 3');
  });

  testWidgets('Clear progress, beside the episodes that were watched, asks '
      'first and stays on the season', (tester) async {
    final library = MemoryLibraryRepository([_watched(1, 2), _watched(3, 2)]);
    final tv = await _pumpDetails(
      tester,
      episodes: madeUpEpisodes(3, 4),
      library: library,
    );
    // It opens on the season watched last.
    await tv.down();
    expect(tv.focused, 'Season 3');
    await tv.right();
    expect(tv.focused, startsWith('Episode 2'));
    await tv.right();
    expect(tv.focused, 'Clear progress, Episode 2');
    // A row without the cell: the episode, and the download column still
    // runs straight down.
    await tv.down();
    expect(tv.focused, startsWith('Episode 3'));
    await tv.up();
    await tv.right();
    await tv.right();
    expect(tv.focused, 'Download episode, Episode 2');
    await tv.down();
    expect(tv.focused, 'Download episode, Episode 3');
    await tv.up();
    await tv.left();
    expect(tv.focused, 'Clear progress, Episode 2');

    // A quick OK twice keeps it.
    await tv.ok();
    expect(tv.focused, 'Keep it');
    expect(find.textContaining('Episode 2 · 10 min left'), findsOneWidget);
    await tv.ok();
    expect(library.rows.keys, ['1002', '3002']);
    expect(tv.focused, 'Clear progress, Episode 2');

    await tv.ok();
    await tv.down();
    expect(tv.focused, 'Clear progress');
    await tv.ok();
    expect(library.rows.keys, ['1002']);
    // Its button is gone: focus is on the one beside it (R7), on the same
    // season, though season 1 is now the one watched last.
    expect(tv.focused, 'Download episode, Episode 2');
    expect(find.text('Download season 3'), findsOneWidget);
    expect(find.textContaining('min left'), findsNWidgets(1)); // Resume S1 E2
  });

  testWidgets("a movie's Clear progress, only once it was watched", (
    tester,
  ) async {
    var tv = await _pumpDetails(tester, id: '3119279');
    expect(find.text('Clear progress'), findsNothing);
    final library = MemoryLibraryRepository([
      WatchProgress(
        videoId: '3119279',
        position: const Duration(minutes: 86),
        duration: const Duration(minutes: 100),
        updatedAt: DateTime(2026, 12, 13),
        title: const LocalizedText(en: 'Eve of Destruction'),
        kind: VideoKind.movies,
      ),
    ]);
    tv = await _pumpDetails(tester, id: '3119279', library: library);
    expect(tv.focused, startsWith('Resume'));
    await tv.right();
    await tv.right();
    await tv.right();
    await tv.right();
    expect(tv.focused, 'Clear progress');
    await tv.ok();
    await tv.down();
    await tv.ok();
    expect(library.rows, isEmpty);
    expect(find.text('Clear progress'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
    expect(tv.focused, anyOf('Favorite', 'Mark as watched', 'Trailer'));
  });

  testWidgets('Trailer shows for a YouTube link only', (tester) async {
    // As on Google TV, where a stub claims every link.
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final (link, shown) in [
      ('https://www.youtube.com/watch?v=abc', true),
      ('https://youtu.be/abc', true),
      ('https://www.imdb.com/video/vi1295501081', false),
    ]) {
      await _pumpDetails(tester, id: '3119279', trailer: link);
      expect(
        find.text('Trailer'),
        shown ? findsOneWidget : findsNothing,
        reason: link,
      );
    }
  });

  testWidgets('Download season, above the episodes, queues the season picked', (
    tester,
  ) async {
    final downloader = FakeDownloader();
    final tv = await _pumpDetails(
      tester,
      episodes: madeUpEpisodes(3, 8),
      downloader: downloader,
    );
    await tv.down();
    await tv.down(); // Season 2
    await tv.right(); // its first episode
    await tv.up();
    expect(tv.focused, 'Download season 2');
    await tv.ok();
    await tv.ok();
    // Each episode is saved one after the other.
    for (var i = 0; i < 10 && downloader.enqueued.length < 8; i++) {
      await _io(tester);
    }
    expect(downloader.enqueued.map((j) => j.taskId), [
      for (var n = 1; n <= 8; n++) '${2000 + n}',
    ]);
    expect(tv.focused, 'Download season 2');
  });

  testWidgets('A quality that would not fit is shown but skipped; when none '
      'fits the TV says so', (tester) async {
    // 2 GB files: with 2.3 GB free, none leaves the 500 MB reserve.
    var tv = await _pumpDetails(
      tester,
      episodes: madeUpEpisodes(1, 2),
      freeSpace: 2300 * 1024 * 1024,
    );
    await tv.down();
    await tv.right();
    await tv.right();
    await tv.ok();
    expect(
      find.text('Not enough space on this device\n2.2 GB free on this TV'),
      findsOneWidget,
    );
    expect(tv.focused, 'OK');
    await tv.ok();
    expect(tv.focused, 'Download episode, Episode 1');

    // With 3 GB free they fit.
    tv = await _pumpDetails(
      tester,
      episodes: madeUpEpisodes(1, 2),
      freeSpace: 3 * 1024 * 1024 * 1024,
    );
    await tv.down();
    await tv.right();
    await tv.right();
    await tv.ok();
    expect(tv.focused, '1080p, 2.0 GB');
    expect(find.text('3.0 GB free on this TV'), findsOneWidget);
  });

  testWidgets('A long one-season show lists only its blocks of 50', (
    tester,
  ) async {
    final tv = await _pumpDetails(tester, episodes: madeUpEpisodes(1, 120));
    await tv.down();
    expect(tv.focused, '1–50');
    await tv.down();
    expect(tv.focused, '51–100');
    await tv.right();
    expect(tv.focused, startsWith('Episode 51'));
    await tv.left();
    await tv.down();
    expect(tv.focused, '101–120');
  });

  testWidgets('A season opens on the episode watched last, however far down', (
    tester,
  ) async {
    final tv = await _pumpDetails(
      tester,
      episodes: madeUpEpisodes(20, 26),
      library: MemoryLibraryRepository([_watched(15, 21)]),
    );
    await tv.down();
    expect(tv.focused, 'Season 15');
    await tv.right();
    expect(tv.focused, startsWith('Episode 21'));
    // Each column goes back to where it was.
    await tv.down();
    expect(tv.focused, startsWith('Episode 22'));
    await tv.left();
    expect(tv.focused, 'Season 15');
    await tv.right();
    expect(tv.focused, startsWith('Episode 22'));
  });

  testWidgets('Cast opens the person page; Back comes back to the person', (
    tester,
  ) async {
    final tv = await _pumpDetails(tester, episodes: madeUpEpisodes(1, 4));
    await tv.down(); // seasons
    await tv.down(); // cast
    final person = tv.focused;
    expect(tv.focusPath, startsWith('1/2:'));
    await tv.ok();
    expect(tv.focusPath, '1/0:0');
    await tv.back();
    expect(tv.focused, person);
  });

  testWidgets('Watched… marks up to an episode, and Undo takes it back', (
    tester,
  ) async {
    final tv = await _pumpDetails(tester, episodes: madeUpEpisodes(2, 4));
    final library = ProviderScope.containerOf(
      tester.element(find.byType(TvApp)),
    ).read(libraryRepositoryProvider) as MemoryLibraryRepository;
    await tv.down();
    await tv.down(); // Season 2
    await tv.right();
    await tv.up();
    await tv.right();
    expect(tv.focused, 'Watched…');
    await tv.ok();
    expect(tv.focused, 'Mark season as watched');
    await tv.down();
    await tv.ok(); // up to…
    await tv.down();
    expect(tv.focused, startsWith('Episode 2'));
    await tv.ok();
    expect(library.rows.keys, {'1001', '1002', '1003', '1004', '2001', '2002'});
    expect(find.text('6 episodes marked as watched'), findsOneWidget);
    await tv.down();
    expect(tv.focused, 'Undo');
    await tv.ok();
    expect(library.rows, isEmpty);
    expect(tv.focused, 'Watched…');
  });

  testWidgets('Unwatching the season on screen keeps it and the focus', (
    tester,
  ) async {
    final tv = await _pumpDetails(tester, episodes: madeUpEpisodes(2, 4));
    final library = ProviderScope.containerOf(
      tester.element(find.byType(TvApp)),
    ).read(libraryRepositoryProvider);
    await library.markWatched(
      const MediaItem(id: '4328', kind: VideoKind.series),
      episodes: [
        Episode(id: '1001', season: 1, episode: 1),
        Episode(id: '2001', season: 2, episode: 1),
      ],
    );
    await tester.pumpAndSettle();
    await tv.down();
    await tv.right();
    await tv.up();
    expect(tv.focused, 'Download season 2');
    await tv.right();
    await tv.ok();
    await tv.press(LogicalKeyboardKey.arrowDown, times: 3);
    expect(tv.focused, 'Mark season as unwatched');
    await tv.ok();
    await tv.ok();
    expect(tv.focused, 'Watched…');
    await tv.left();
    expect(tv.focused, 'Download season 2');
  });

  testWidgets('Apple TV, without downloads, has Watched… too', (tester) async {
    debugIsAppleTvOverride = true;
    addTearDown(() => debugIsAppleTvOverride = null);
    final tv = await _pumpDetails(tester, episodes: madeUpEpisodes(1, 3));
    await tv.down();
    await tv.right();
    expect(tv.focused, startsWith('Episode 1'));
    await tv.up();
    expect(tv.focused, 'Watched…');
    await tv.down();
    expect(tv.focused, startsWith('Episode 1'));
  });

  testWidgets('No traps on a series page', (tester) async {
    final reached = await expectNoTraps(
      tester,
      pumpScreen: () => _pumpDetails(tester, episodes: madeUpEpisodes(2, 4)),
      leftScreen: () => _exits.isNotEmpty,
      backChecks: 10,
    );
    expect(reached, containsAll(['Play', 'Season 2', 'Watched…']));
    expect(reached.where((l) => l.startsWith('Download season ')), isNotEmpty);
  });

  testWidgets('No traps with episodes that were watched', (tester) async {
    final reached = await expectNoTraps(
      tester,
      pumpScreen: () => _pumpDetails(
        tester,
        // One season: moving onto another takes the watched rows away.
        episodes: madeUpEpisodes(1, 4),
        library: MemoryLibraryRepository([_watched(1, 1), _watched(1, 3)]),
      ),
      leftScreen: () => _exits.isNotEmpty,
      backChecks: 10,
    );
    expect(
      reached,
      containsAll(['Clear progress, Episode 1', 'Clear progress, Episode 3']),
    );
  });

  testWidgets('No traps on a movie page', (tester) async {
    final reached = await expectNoTraps(
      tester,
      pumpScreen: () => _pumpDetails(tester, id: '3119279'),
      leftScreen: () => _exits.isNotEmpty,
      backChecks: 8,
    );
    expect(reached, containsAll(['Play', 'Download', 'Mark as watched']));
  });
}
