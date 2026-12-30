import 'dart:async';
import 'dart:io';

import 'package:cinemakom/app/widgets/bulb_loader.dart';
import 'package:cinemakom/app/widgets/error_view.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/features/downloads/downloads_screen.dart';
import 'package:cinemakom/features/downloads/saved_series_screen.dart';
import 'package:cinemakom/features/home/widgets/home_hero.dart';
import 'package:cinemakom/features/home/widgets/offline_notice.dart';
import 'package:cinemakom/features/home/widgets/saved_row.dart';
import 'package:cinemakom/features/library/widgets/continue_card.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../helpers/app_harness.dart';
import '../../helpers/fake_no_media_folder.dart';
import '../../helpers/fake_reachability.dart';
import '../../repositories/fake_api_client.dart';

/// The Offline Home on phones and desktop (docs/OFFLINE.md §4.5).
final _dir = Directory.systemTemp.createTempSync('offline-home').path;
final _day = DateTime(2026, 12);

Download _saved(
  String id, {
  required String title,
  String? titleAr,
  String? series,
  int episode = 1,
  int day = 0,
  DownloadStatus status = DownloadStatus.complete,
}) {
  File(p.join(_dir, '$id.mp4')).writeAsBytesSync(const [0]);
  return Download(
    videoId: id,
    titleId: series ?? id,
    title: LocalizedText(en: title, ar: titleAr),
    season: series == null ? null : 1,
    episode: series == null ? null : episode,
    kind: series == null ? VideoKind.movies : VideoKind.series,
    year: 2020,
    quality: '1080p',
    baseDirectory: 'root',
    directory: _dir,
    fileName: '$id.mp4',
    totalBytes: 1,
    status: status,
    addedAt: _day.add(Duration(days: day)),
  );
}

WatchProgress _watched(String id, {String? series, required int day}) =>
    WatchProgress(
      videoId: id,
      seriesId: series,
      season: series == null ? null : 1,
      episode: series == null ? null : 1,
      position: const Duration(minutes: 20),
      duration: const Duration(minutes: 100),
      updatedAt: _day.add(Duration(days: day)),
      title: LocalizedText(en: 'Title $id'),
      kind: series == null ? VideoKind.movies : VideoKind.series,
    );

MemoryDownloadStore _downloads() => MemoryDownloadStore([
  _saved('1', title: 'Old movie', titleAr: 'فيلم قديم'),
  _saved('2', title: 'New movie', day: 2),
  _saved('31', title: 'A show', series: '3', day: 1),
  _saved('32', title: 'A show', series: '3', day: 1, episode: 2),
  _saved('4', title: 'Half', day: 9, status: DownloadStatus.paused),
]);

List<String> _titles(WidgetTester tester, Type row) => [
  for (final e
      in find
          .descendant(of: find.byType(row), matching: find.byType(PosterCard))
          .evaluate())
    (e.widget as PosterCard).item.title.en!,
];

void main() {
  const offline = "YOU'RE OFFLINE";
  const still = 'Your downloads still play.';

  Future<FakeReachability> pump(
    WidgetTester tester, {
    MemoryDownloadStore? downloads,
    MemoryLibraryRepository? library,
    FakeReachability? reach,
    FakeApiClient? api,
    String language = 'en',
    double width = 390,
    double height = 844,
    double? ratio,
    FakeNoMediaFolder? noMedia,
  }) async {
    final r = reach ?? FakeReachability(answers: false, online: false);
    await pumpApp(
      tester,
      reach: r,
      api: gated(api ?? fixtureApi(), r),
      downloads: downloads,
      noMedia: noMedia,
      library: library,
      store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      width: width,
      height: height,
      devicePixelRatio: ratio,
    );
    return r;
  }

  testWidgets('one message, the downloads, then Continue watching', (
    tester,
  ) async {
    await pump(
      tester,
      downloads: _downloads(),
      library: MemoryLibraryRepository([
        _watched('9', day: 8),
        _watched('1', day: 5),
      ]),
    );
    expect(find.text(offline), findsOneWidget);
    expect(find.text(still), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('FEATURED'), findsNothing);
    // The last watched first, then the last added; not the unfinished one
    expect(_titles(tester, SavedRow), ['Old movie', 'New movie', 'A show']);
    expect(find.text('2 episodes'), findsOneWidget);
    expect(find.text('1080p'), findsNWidgets(2));
    // What's downloaded first, though 9 was watched after it
    final cards = tester.widgetList<ContinueCard>(find.byType(ContinueCard));
    expect([for (final c in cards) c.entry.videoId], ['1', '9']);
    expect(find.text('80 min left'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(SavedRow)).dy,
      lessThan(tester.getTopLeft(find.byType(ContinueCard).first).dy),
    );
  });

  testWidgets('nothing downloaded or watched: the message alone', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(still), findsNothing);
    expect(find.text('ON THIS DEVICE'), findsNothing);
  });

  testWidgets('a movie plays, a series opens its episodes, See all', (
    tester,
  ) async {
    await pump(tester, downloads: _downloads());
    await tester.tap(find.text('A show'));
    await tester.pumpAndSettle();
    expect(find.byType(SavedSeriesScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(SavedSeriesScreen), findsNothing);
    expect(find.byType(OfflineNotice), findsOneWidget);

    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsScreen), findsOneWidget);
    await tapTab(tester, 'Home');

    await tester.tap(find.text('New movie'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerScreen), findsOneWidget);
  });

  // docs/DOWNLOADS.md §5.6b: offline there's nothing to stream instead.
  testWidgets('a download from before a reinstall asks for its folder, and '
      "plays once it's allowed", (tester) async {
    final noMedia = FakeNoMediaFolder()
      ..granted = false
      ..answer = 'cancelled';
    await pump(tester, downloads: _downloads(), noMedia: noMedia);
    final movie = _downloads().rows['2']!;
    noMedia.old.add(p.join(movie.directory, movie.fileName));

    await tester.tap(find.text('New movie'));
    await tester.pumpAndSettle();
    expect(find.text('Allow the download folder'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(noMedia.asked, 0);
    expect(find.byType(PlayerScreen), findsNothing);
    expect(find.textContaining('Android needs your OK'), findsOneWidget);

    // Asked again each time, for there's no other way to play it.
    noMedia.answer = 'granted';
    await tester.tap(find.text('New movie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(noMedia.asked, 1);
    expect(find.byType(PlayerScreen), findsOneWidget);
  });

  testWidgets("what isn't downloaded says so instead of opening the player", (
    tester,
  ) async {
    await pump(
      tester,
      library: MemoryLibraryRepository([_watched('9', day: 1)]),
    );
    expect(find.text('Needs a connection'), findsOneWidget);
    expect(find.textContaining('min left'), findsNothing);
    await tester.tap(find.byType(ContinueCard));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PlayerScreen), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text("You're offline."),
      ),
      findsOneWidget,
    );
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('back: Home takes its place, the downloads stay until Home is '
      'left', (tester) async {
    final reach = await pump(
      tester,
      downloads: _downloads(),
      library: MemoryLibraryRepository([_watched('9', day: 8)]),
    );
    reach.comeBack();
    await tester.pumpAndSettle();
    expect(find.byType(OfflineNotice), findsNothing);
    expect(find.text('TENET'), findsOneWidget);
    expect(find.byType(SavedRow), findsOneWidget);
    expect(find.text('80 min left'), findsOneWidget);

    await tapTab(tester, 'Search');
    await tapTab(tester, 'Home');
    expect(find.byType(SavedRow), findsNothing);
    expect(find.text('TENET'), findsOneWidget);
  });

  testWidgets('back: it waits for the hero, without saying offline', (
    tester,
  ) async {
    final banners = Completer<Object?>();
    final fixtures = fixtureApi();
    final reach = await pump(
      tester,
      downloads: _downloads(),
      api: FakeApiClient([
        FakeApiClient.path('banner/', (ApiRequest _) => banners.future),
        ...fixtures.routes,
      ]),
    );
    final row = tester.getTopLeft(find.byType(SavedRow));
    reach.comeBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OfflineNotice), findsOneWidget);
    expect(find.byType(BulbLoader), findsOneWidget);
    expect(find.text(offline).hitTestable(), findsNothing);
    expect(tester.getTopLeft(find.byType(SavedRow)), row);
    banners.completeError(const ApiException(ApiErrorKind.http));
    await tester.pumpAndSettle();
    // Cinemana answered: Home, with its own error
    expect(find.byType(OfflineNotice), findsNothing);
    expect(find.byType(HomeHero), findsOneWidget);
    expect(find.byType(ErrorView), findsOneWidget);
  });

  testWidgets('Try again: busy while it asks, then Home', (tester) async {
    final reach = await pump(tester);
    final asked = reach.checks;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.byType(BulbLoader), findsOneWidget);
    expect(reach.checks, greaterThan(asked));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(BulbLoader), findsNothing);
    expect(find.text(offline), findsOneWidget);

    reach.answers = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('TENET'), findsOneWidget);
  });

  testWidgets('pull to refresh asks too, and takes nothing away', (
    tester,
  ) async {
    final reach = await pump(tester);
    reach.answers = true;
    await tester.fling(find.text(offline), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('TENET'), findsOneWidget);

    reach.lose(network: false);
    await tester.pumpAndSettle();
    await tester.fling(
      find.byType(HomeHero),
      const Offset(0, 400),
      1000,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('TENET'), findsOneWidget);
    expect(find.byType(OfflineNotice), findsNothing);
    expect(find.byType(ErrorView), findsNothing);
  });

  for (final language in ['en', 'ar']) {
    testWidgets('fits at 2× text, upright and sideways ($language)', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in const [Size(360, 740), Size(740, 360)]) {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          downloads: _downloads(),
          library: MemoryLibraryRepository([_watched('9', day: 8)]),
          reach: FakeReachability(answers: false),
          language: language,
          width: size.width,
          height: size.height,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.byType(OfflineNotice), findsOneWidget);
      }
    });
  }

  group('desktop', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

    testWidgets('F5 tries again; a right-click offers the Downloads menu', (
      tester,
    ) async {
      final reach = await pump(
        tester,
        downloads: _downloads(),
        width: 1280,
        height: 800,
        ratio: 1,
      );
      await tester.tap(find.text('A show'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Go to series'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      reach.answers = true;
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      expect(find.byType(OfflineNotice), findsNothing);
    }, variant: desktop);
  });
}
