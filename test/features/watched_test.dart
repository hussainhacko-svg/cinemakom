// Watched marks on Details, and the New episodes row (docs/WATCHED.md).

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/series_check.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/features/home/widgets/new_episodes_row.dart';
import 'package:cinemakom/features/library/library_providers.dart';
import 'package:cinemakom/features/library/new_episodes_providers.dart';
import 'package:cinemakom/features/library/widgets/watched_button.dart';
import 'package:cinemakom/features/player/player_controller.dart';
import 'package:cinemakom/tv/tv_app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixture.dart';
import '../helpers/app_harness.dart';
import '../repositories/fake_api_client.dart';
import '../tv/tv_driver.dart';

List<Object?> _episodes(int count, {int seasons = 1}) {
  final model = (fixture('series_episodes')! as List).first as Map;
  return [
    for (var s = 1; s <= seasons; s++)
      for (var n = 1; n <= count; n++)
        {
          ...model,
          'nb': '${s * 1000 + n}',
          'season': '$s',
          'episodeNummer': '$n',
        },
  ];
}

const _series = MediaItem(
  id: '4328',
  title: LocalizedText(en: 'Friends', ar: 'الأصدقاء'),
  kind: VideoKind.series,
);

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)));

Future<void> _show(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

/// Friends known up to episode 3, with 4 (and 5) new.
MemoryLibraryRepository _withNews({int count = 1}) {
  final library = MemoryLibraryRepository(
    [
      WatchProgress(
        videoId: '1003',
        seriesId: '4328',
        season: 1,
        episode: 3,
        position: const Duration(minutes: 22),
        duration: const Duration(minutes: 22),
        updatedAt: DateTime(2026, 11, 19),
        title: _series.title,
        kind: VideoKind.series,
      ),
    ],
    const [_series],
  );
  library.checks['4328'] = SeriesCheck(
    seriesId: '4328',
    known: {for (var n = 1; n <= 3; n++) (1, n)},
    fresh: {for (var n = 4; n < 4 + count; n++) (1, n)},
    checkedAt: DateTime.now(),
    foundAt: DateTime.now(),
  );
  return library;
}

void main() {
  for (final language in ['en', 'ar']) {
    testWidgets('an episode\'s check marks it, and Undo ($language)', (
      tester,
    ) async {
      final library = MemoryLibraryRepository();
      await pumpApp(
        tester,
        store: MemoryPreferenceStore({PreferenceKeys.language: language}),
        library: library,
        api: fixtureApi([FakeApiClient.path('videoSeason/', _episodes(4))]),
      );
      _container(tester).read(routerProvider).push('/home/title/4328');
      await tester.pumpAndSettle();
      final check = find.byType(EpisodeWatchedButton).at(1);
      await _show(tester, check);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(library.rows.keys, ['1002']);
      expect(library.rows['1002']!.isFinished, isTrue);
      await tester.tap(find.text(language == 'en' ? 'Undo' : 'تراجع'));
      await tester.pumpAndSettle();
      expect(library.rows, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Watched… marks up to an episode, then the season back', (
    tester,
  ) async {
    final library = MemoryLibraryRepository();
    await pumpApp(
      tester,
      library: library,
      api: fixtureApi([FakeApiClient.path('videoSeason/', _episodes(4))]),
    );
    _container(tester).read(routerProvider).push('/home/title/4328');
    await tester.pumpAndSettle();
    final button = find.byType(SeasonWatchedButton);
    await _show(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Mark season as unwatched'), findsNothing);
    await tester.tap(find.text('Mark watched up to…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Episode 3').last);
    await tester.pumpAndSettle();
    expect(library.rows.keys, {'1001', '1002', '1003'});
    expect(find.text('3 episodes marked as watched'), findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark season as unwatched'));
    await tester.pumpAndSettle();
    expect(library.rows, isEmpty);
  });

  testWidgets('unchecking the episode watched last keeps its season on '
      'screen', (tester) async {
    final library = MemoryLibraryRepository();
    await library.markWatched(
      _series,
      episodes: [
        Episode(id: '1001', season: 1, episode: 1),
        Episode(id: '2001', season: 2, episode: 1),
      ],
    );
    await pumpApp(
      tester,
      library: library,
      api: fixtureApi([
        FakeApiClient.path('videoSeason/', _episodes(3, seasons: 2)),
      ]),
    );
    _container(tester).read(routerProvider).push('/home/title/4328');
    await tester.pumpAndSettle();
    final check = find.byType(EpisodeWatchedButton).first;
    await _show(tester, check);
    String first() => tester.widget<EpisodeWatchedButton>(check).episode.id;
    expect(first(), '2001');
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(library.rows.keys, ['1001']);
    expect(first(), '2001');
  });

  testWidgets('a favorite added on Details knows its episodes at once', (
    tester,
  ) async {
    final library = MemoryLibraryRepository();
    await pumpApp(
      tester,
      library: library,
      api: fixtureApi([FakeApiClient.path('videoSeason/', _episodes(2))]),
    );
    _container(tester).read(routerProvider).push('/home/title/4328');
    await tester.pumpAndSettle();
    await library.addFavorite(_series);
    await tester.pumpAndSettle();
    expect(library.checks['4328']!.known, {(1, 1), (1, 2)});
  });

  testWidgets('Details left open in another tab does not clear the news', (
    tester,
  ) async {
    final library = MemoryLibraryRepository(const [], const [_series]);
    var count = 1;
    await pumpApp(
      tester,
      library: library,
      api: fixtureApi([
        FakeApiClient.path('videoSeason/', (ApiRequest _) => _episodes(count)),
      ]),
    );
    final router = _container(tester).read(routerProvider)..go('/search');
    await tester.pumpAndSettle();
    router.push('/search/title/4328');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    count = 2;
    library.checks['4328'] = SeriesCheck(
      seriesId: '4328',
      known: const {(1, 1)},
      checkedAt: DateTime(2026),
    );
    await _container(tester).read(newEpisodesCheckerProvider).run();
    await tester.pumpAndSettle();
    expect(library.checks['4328']!.fresh, {(1, 2)});
  });

  testWidgets('a movie\'s Watched pill switches it', (tester) async {
    final library = MemoryLibraryRepository();
    await pumpApp(tester, library: library);
    _container(tester).read(routerProvider).push('/home/title/3119279');
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(
      tester.element(find.text('Mark as watched')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as watched'));
    await tester.pumpAndSettle();
    expect(library.rows['3119279']!.isFinished, isTrue);
    await tester.tap(find.text('Watched'));
    await tester.pumpAndSettle();
    expect(library.rows, isEmpty);
  });

  testWidgets('Home shows the new episode, not twice; Details clears it', (
    tester,
  ) async {
    final library = _withNews();
    await pumpApp(
      tester,
      library: library,
      api: fixtureApi([FakeApiClient.path('videoSeason/', _episodes(4))]),
    );
    final note = find.descendant(
      of: find.byType(NewEpisodesRow),
      matching: find.text('S1 E4'),
    );
    await _show(tester, note);
    final home = _container(tester).listen(homeContinueProvider, (_, _) {});
    final tab = _container(tester).listen(continueEntriesProvider, (_, _) {});
    await tester.pumpAndSettle();
    expect(tab.read().value!.single.upNext!.id, '1004');
    expect(home.read(), isEmpty);
    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(library.checks['4328']!.fresh, isEmpty);
    expect(library.checks['4328']!.known, contains((1, 4)));
    _container(tester).read(routerProvider).pop();
    await tester.pumpAndSettle();
    expect(find.text('NEW EPISODES'), findsNothing);
    expect(home.read().single.upNext!.id, '1004');
  });

  testWidgets('TV Home has the row, and OK opens Details', (tester) async {
    final library = _withNews(count: 2);
    await pumpApp(
      tester,
      tv: true,
      library: library,
      api: fixtureApi([FakeApiClient.path('videoSeason/', _episodes(5))]),
    );
    final tv = TvDriver(tester);
    for (var i = 0; i < 4 && !tv.focused.contains('new episodes'); i++) {
      await tv.down();
    }
    expect(tv.focused, 'Friends, 2 new episodes');
    await tv.ok();
    expect(library.checks['4328']!.fresh, isEmpty);
    expect(find.byType(TvApp), findsOneWidget);
  });

  group('the check', () {
    Future<(FakeApiClient, MemoryLibraryRepository, NewEpisodesChecker)> start(
      WidgetTester tester, {
      required Object? Function() answer,
      DateTime? checkedAt,
    }) async {
      final library = MemoryLibraryRepository(const [], const [_series]);
      library.checks['4328'] = SeriesCheck(
        seriesId: '4328',
        known: const {(1, 1), (1, 2)},
        checkedAt: checkedAt ?? DateTime(2026),
      );
      final api = fixtureApi([
        FakeApiClient.path('videoSeason/', (ApiRequest _) => answer()),
      ]);
      await pumpApp(tester, library: library, api: api);
      return (
        api,
        library,
        _container(tester).read(newEpisodesCheckerProvider),
      );
    }

    testWidgets('finds a new episode by itself, a moment after Home', (
      tester,
    ) async {
      final (_, library, _) = await start(tester, answer: () => _episodes(3));
      await tester.pump(NewEpisodesChecker.startDelay);
      await tester.pumpAndSettle();
      expect(library.checks['4328']!.fresh, {(1, 3)});
    });

    testWidgets('asks at most every 6 hours', (tester) async {
      var asked = 0;
      final (_, library, checker) = await start(
        tester,
        checkedAt: DateTime.now().subtract(const Duration(hours: 5)),
        answer: () {
          asked++;
          return _episodes(3);
        },
      );
      await checker.run();
      expect(asked, 0);
      expect(library.checks['4328']!.fresh, isEmpty);
    });

    testWidgets('offline, it stops instead of trying every favorite', (
      tester,
    ) async {
      final asked = <String>{};
      final library = MemoryLibraryRepository(const [], [
        for (var i = 0; i < 20; i++)
          MediaItem(id: 's$i', kind: VideoKind.series),
      ]);
      await pumpApp(
        tester,
        library: library,
        api: fixtureApi([
          FakeApiClient.path('videoSeason/', (ApiRequest r) {
            asked.add(r.path);
            throw const ApiException(ApiErrorKind.network);
          }),
        ]),
      );
      await _container(tester).read(newEpisodesCheckerProvider).run();
      expect(asked.length, inInclusiveRange(1, 2));
    });

    testWidgets('waits while a video plays, and a failure keeps what is '
        'stored', (tester) async {
      var asked = 0;
      final (_, library, checker) = await start(
        tester,
        answer: () {
          asked++;
          throw StateError('offline');
        },
      );
      PlayerController.openCount++;
      await checker.run();
      PlayerController.openCount--;
      expect(asked, 0);
      await checker.run();
      expect(asked, greaterThan(0));
      expect(library.checks['4328']!.known, {(1, 1), (1, 2)});
      expect(library.checks['4328']!.checkedAt, DateTime(2026));
    });
  });
}
