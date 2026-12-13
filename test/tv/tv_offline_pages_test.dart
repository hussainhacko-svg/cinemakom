import 'dart:io';

import 'package:cinemakom/app/navigation_args.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/tv/player/tv_player_screen.dart';
import 'package:cinemakom/tv/screens/details/tv_details_screen.dart';
import 'package:cinemakom/tv/tv_app.dart';
import 'package:cinemakom/tv/tv_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../features/player/fake_engine.dart';
import '../fixture.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_reachability.dart';
import 'reachability.dart';
import 'tv_driver.dart';

/// Details, Search and the player on TV without Cinemana (docs/OFFLINE.md
/// §4.7), and the focus when it comes back (O8).
final _dir = Directory.systemTemp.createTempSync('tv-offline-pages').path;

Download _episode(int season, int n) {
  final id = '${season * 1000 + n}';
  File(p.join(_dir, '$id.mp4')).writeAsBytesSync(const [0]);
  return Download(
    videoId: id,
    titleId: '4328',
    title: const LocalizedText(en: 'A show'),
    season: season,
    episode: n,
    kind: VideoKind.series,
    quality: '1080p',
    baseDirectory: 'root',
    directory: _dir,
    fileName: '$id.mp4',
    totalBytes: 1,
    status: DownloadStatus.complete,
    addedAt: DateTime(2026, 12),
  );
}

/// The server's list: 6 episodes in each of 2 seasons.
List<Object?> _all() {
  final model = (fixture('series_episodes')! as List).first as Map;
  return [
    for (final s in [1, 2])
      for (var n = 1; n <= 6; n++)
        {
          ...model,
          'nb': '${s * 1000 + n}',
          'season': '$s',
          'episodeNummer': '$n',
        },
  ];
}

void main() {
  const offline = "You're offline.";
  late FakeReachability reach;

  Future<TvDriver> pump(
    WidgetTester tester, {
    List<Download> downloads = const [],
    bool answers = false,
    String language = 'en',
    FakeEngine? engine,
    String? title = '4328',
    Duration list = Duration.zero,
  }) async {
    await tester.pumpWidget(const SizedBox());
    reach = FakeReachability(answers: answers, online: answers);
    await pumpApp(
      tester,
      tv: true,
      reach: reach,
      api: gated(
        fixtureApi([
          (
            (r) => r.path.contains('videoSeason/'),
            (_) async {
              if (list > Duration.zero) await Future<void>.delayed(list);
              return _all();
            },
          ),
        ]),
        reach,
      ),
      downloads: MemoryDownloadStore(downloads),
      store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      engine: engine,
    );
    if (title != null) {
      ProviderScope.containerOf(tester.element(find.byType(TvApp)))
          .read(tvRouterProvider)
          .push(
            '/home/title/$title',
            extra: TitleArgs(
              MediaItem(
                id: title,
                title: const LocalizedText(en: 'A show'),
                kind: title == '4328' ? VideoKind.series : VideoKind.movies,
              ),
            ),
          );
      await tester.pumpAndSettle();
    }
    return TvDriver(tester);
  }

  testWidgets('a series: one message, its downloaded episodes', (tester) async {
    final tv = await pump(
      tester,
      downloads: [_episode(1, 4), _episode(1, 6), _episode(2, 1)],
    );
    expect(tv.focused, 'Play · S1 E4');
    expect(find.text(offline), findsOneWidget);
    expect(find.text('MORE LIKE THIS'), findsNothing);
    expect(find.text('Episode 4'), findsOneWidget);
    expect(find.text('Episode 6'), findsOneWidget);
    expect(find.text('Episode 5'), findsNothing);
    expect(find.text('Download season 1'), findsNothing);

    await tv.down();
    expect(tv.focused, 'Season 1');
    await tv.down();
    expect(tv.focused, 'Season 2');
    await tv.right();
    expect(tv.focused, startsWith('Episode 1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TvPlayerScreen), findsOneWidget);
  });

  testWidgets('back, on an episode: the focus stays on it until it leaves', (
    tester,
  ) async {
    final tv = await pump(tester, downloads: [_episode(2, 4), _episode(2, 6)]);
    await tv.down();
    await tv.right();
    await tv.down();
    expect(tv.focused, startsWith('Episode 6'));
    reach.comeBack();
    await tester.pumpAndSettle();
    expect(find.text(offline), findsNothing);
    expect(tv.focused, startsWith('Episode 6'));
    expect(find.text('Episode 5'), findsNothing);

    // Up to Play, and the season has the rest
    await tv.up();
    await tv.up();
    expect(tv.focused, contains('Play'));
    expect(find.text('Episode 5'), findsOneWidget);
    expect(find.text('Download season 2'), findsOneWidget);
    await tv.down();
    expect(tv.focused, 'Season 2');
  });

  testWidgets('back, the list after the details: the focus still stays', (
    tester,
  ) async {
    final tv = await pump(
      tester,
      downloads: [_episode(2, 4), _episode(2, 6)],
      list: const Duration(seconds: 2),
    );
    await tv.down();
    await tv.right();
    await tv.down();
    expect(tv.focused, startsWith('Episode 6'));
    reach.comeBack();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tv.focused, startsWith('Episode 6'), reason: '${i * 100} ms');
    }
    expect(find.text(offline), findsNothing);
    await tv.up();
    await tv.up();
    expect(find.text('Episode 5'), findsOneWidget);
  });

  testWidgets('back, on Play: the focus stays, the page fills', (tester) async {
    final tv = await pump(tester, downloads: [_episode(1, 4)]);
    reach.comeBack();
    await tester.pumpAndSettle();
    expect(tv.focused, startsWith('Play'));
    expect(find.text(offline), findsNothing);
    expect(find.text('Episode 1'), findsOneWidget);
  });

  testWidgets('gone while the page is open: nothing changes', (tester) async {
    final tv = await pump(tester, answers: true, downloads: [_episode(1, 4)]);
    await tv.down();
    await tv.right();
    final (path, label) = (tv.focusPath, tv.focused);
    reach.lose(network: false);
    await tester.pumpAndSettle();
    expect((tv.focusPath, tv.focused), (path, label));
    expect(find.text('Episode 1'), findsOneWidget);

    // What isn't here says why
    await tv.ok();
    expect(find.byType(TvPlayerScreen), findsNothing);
    expect(find.text("YOU'RE OFFLINE"), findsOneWidget);
    expect(tv.focused, 'OK');
    await tv.ok();
    expect((tv.focusPath, tv.focused), (path, label));
  });

  testWidgets("a movie that isn't here: Play and Download say why at once", (
    tester,
  ) async {
    final tv = await pump(tester, title: '7');
    expect(tv.focused, 'Play');
    expect(find.text(offline), findsOneWidget);
    await tv.ok();
    expect(tv.focused, 'OK');
    await tv.ok();
    await tv.right();
    expect(tv.focused, 'Download');
    await tv.ok();
    expect(tv.focused, 'OK');
    expect(find.text(offline), findsNWidgets(2));
    await tv.ok();
    expect(tv.focused, 'Download');
  });

  testWidgets('the player offers a later episode, and waits for OK', (
    tester,
  ) async {
    final engine = FakeEngine();
    final tv = await pump(
      tester,
      engine: engine,
      downloads: [_episode(1, 4), _episode(1, 6)],
    );
    Future<void> disk() async {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await disk();
    expect(engine.opened, hasLength(1));
    engine.emitReady(
      duration: const Duration(minutes: 22),
      at: const Duration(minutes: 20, seconds: 30),
    );
    await tester.pump();
    expect(find.text('Next downloaded'), findsOneWidget); // The button
    engine.emitPosition(const Duration(minutes: 21, seconds: 55));
    await tester.pump(TvPlayerScreen.hideAfter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Season 1 · Episode 6'), findsWidgets);
    expect(tv.focused, 'Play now');
    engine.emitCompleted();
    await tester.pump(const Duration(seconds: 30));
    expect(tv.focused, 'Play now');
    expect(engine.opened, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await disk();
    expect(engine.opened, hasLength(2));
    expect(engine.opened.last.source.uri, endsWith('1006.mp4'));
  });

  testWidgets('a genre says why at once, with Try again', (tester) async {
    final tv = await pump(tester, title: null);
    final router = ProviderScope.containerOf(
      tester.element(find.byType(TvApp)),
    ).read(tvRouterProvider)..go('/search');
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/search');
    await tv.focusLabel('Action');
    await tv.ok();
    expect(find.text(offline), findsOneWidget);
    expect(tv.focused, 'Try again');
  });

  for (final language in ['en', 'ar']) {
    for (final full in [true, false]) {
      testWidgets('no traps in Details ${full ? 'with' : 'without'} downloads '
          '($language)', (tester) async {
        await expectNoTraps(
          tester,
          pumpScreen: () => pump(
            tester,
            language: language,
            downloads: full
                ? [_episode(1, 4), _episode(1, 6), _episode(2, 1)]
                : const [],
          ),
          leftScreen: () => find.byType(TvDetailsScreen).evaluate().isEmpty,
        );
      });
    }
  }
}
