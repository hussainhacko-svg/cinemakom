// K3 in the app (docs/DESKTOP.md §5.3–5.5): every horizontal list works
// with a mouse, the mouse's back button goes back, and wide windows cap
// the parts you read.

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/widgets/media_row.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/app/widgets/row_scroller.dart';
import 'package:cinemakom/app/widgets/tab_page.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/features/details/details_screen.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:cinemakom/features/settings/activity_log_screen.dart';
import 'package:cinemakom/features/settings/settings_screen.dart';
import 'package:cinemakom/features/settings/widgets/settings_group.dart';

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../features/episode_list_test.dart' show longSeason;
import '../fixture.dart';
import '../helpers/app_harness.dart';
import '../repositories/fake_api_client.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

Future<void> _push(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(location);
  await tester.pumpAndSettle();
}

const _min = Duration(minutes: 1);

/// Featured with 20 titles (the fixture's six over and over), more than a
/// 1280 dp window shows.
FakeApiClient _longFeatured() => fixtureApi([
  FakeApiClient.path('featuredMovies/', (ApiRequest r) {
    if (requestedPage(r) != 0) return const [];
    final six = (fixture('featured')! as List).cast<Map<String, Object?>>();
    return [
      for (var i = 0; i < 20; i++)
        {...six[i % six.length], 'nb': '${900000 + i}'},
    ];
  }),
]);

final _dir = Directory.systemTemp.createTempSync('k3-dl').path;

/// A finished movie download, with its file.
Download _download(String id) {
  File('$_dir/$id.mp4').writeAsBytesSync(const [0]);
  return Download(
    videoId: id,
    titleId: id,
    title: LocalizedText(en: 'Title $id'),
    kind: VideoKind.movies,
    quality: '1080p',
    baseDirectory: 'root',
    directory: _dir,
    fileName: '$id.mp4',
    status: DownloadStatus.complete,
    totalBytes: 1024 * 1024 * 1024,
    addedAt: DateTime(2026, 11, 19),
  );
}

/// Two titles in Continue watching, so Home has its Continue row.
MemoryLibraryRepository _watching() => MemoryLibraryRepository([
  WatchProgress(
    videoId: '3119279',
    position: _min * 50,
    duration: _min * 100,
    updatedAt: DateTime(2026, 11, 19, 12),
    title: const LocalizedText(en: 'Eve of Destruction'),
    kind: VideoKind.movies,
  ),
  WatchProgress(
    videoId: '4401',
    seriesId: '4328',
    season: 2,
    episode: 1,
    position: _min * 10,
    duration: _min * 100,
    updatedAt: DateTime(2026, 11, 19, 13),
    title: const LocalizedText(en: 'Friends'),
    kind: VideoKind.series,
  ),
]);

/// Every horizontal list on screen scrolls with a mouse: it sits in a
/// [DesktopRowScroller] (or, the hero, a [MouseDragScroll]).
void _expectEveryRowScrolls(WidgetTester tester, String screen) {
  final rows = find.byWidgetPredicate(
    (w) =>
        w is Scrollable && w.axisDirection == AxisDirection.right ||
        w is Scrollable && w.axisDirection == AxisDirection.left,
  );
  expect(rows, findsWidgets, reason: '$screen has no rows');
  for (final row in rows.evaluate()) {
    // A one-line text field scrolls its own text (the top bar's search).
    if (row.findAncestorWidgetOfExactType<EditableText>() != null) continue;
    final ok = find
        .ancestor(
          of: find.byElementPredicate((e) => e == row),
          matching: find.byWidgetPredicate(
            (w) => w is DesktopRowScroller || w is MouseDragScroll,
          ),
        )
        .evaluate()
        .isNotEmpty;
    expect(ok, isTrue, reason: '$screen: a row without the mouse: $row');
  }
}

Future<TestGesture> _mouse(WidgetTester tester, {int buttons = 0}) async {
  final g = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: buttons == 0 ? kPrimaryButton : buttons,
  );
  await g.addPointer(location: const Offset(5, 795));
  addTearDown(g.removePointer);
  return g;
}

/// The mouse's back button, clicked over the middle of the window.
Future<void> _mouseBack(
  WidgetTester tester, {
  int button = kBackMouseButton,
}) async {
  final g = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: button,
  );
  final at = tester.getCenter(find.byType(CinemakomApp));
  await g.addPointer(location: at);
  await g.down(at);
  await g.up();
  await g.removePointer();
  await tester.pumpAndSettle();
}

/// What the app asked the system to do (SystemNavigator.pop quits it).
List<String> _systemCalls(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      calls.add(call.method);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

void main() {
  group('rows', () {
    for (final language in ['en', 'ar']) {
      testWidgets('every horizontal list scrolls with the mouse ($language)', (
        tester,
      ) async {
        await pumpApp(
          tester,
          store: MemoryPreferenceStore({PreferenceKeys.language: language}),
          library: _watching(),
          api: fixtureApi([
            // Friends with one long season: range chips under the seasons.
            FakeApiClient.path('videoSeason/', longSeason(120)),
          ]),
          width: 1280,
          height: 800,
          devicePixelRatio: 1,
        );
        _expectEveryRowScrolls(tester, 'Home');
        // Down past the hero: Continue and the poster rows.
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
        _expectEveryRowScrolls(tester, 'Home, scrolled');
        expect(
          find.byType(DesktopRowScroller),
          findsAtLeastNWidgets(3),
          reason: 'Continue and the poster rows in view',
        );
        await _push(tester, '/home/title/3119279');
        _expectEveryRowScrolls(tester, 'Details (movie)');
        await _push(tester, '/home/title/4328');
        // Down to the episodes and the cast.
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        _expectEveryRowScrolls(tester, 'Details (series)');
        // A genre with series in three languages: the language chips.
        await _push(tester, '/home/genre/149');
        await tester.tap(
          find.text(language == 'ar' ? 'مسلسلات' : 'Series').last,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(language == 'ar' ? 'اليابانية' : 'Japanese'),
          findsOneWidget,
        );
        _expectEveryRowScrolls(tester, 'Genre');
      }, variant: _desktop);
    }

    testWidgets('› on a poster row moves whole posters and lines the next '
        'one up with the gutter', (tester) async {
      await pumpApp(
        tester,
        api: _longFeatured(),
        width: 1280,
        height: 800,
        devicePixelRatio: 1,
      );
      final featured = find.ancestor(
        of: find.text('FEATURED'),
        matching: find.byType(MediaRow),
      );
      await tester.scrollUntilVisible(featured, 200, scrollable: pageScroll);
      await tester.pumpAndSettle();
      final row = find.descendant(
        of: featured,
        matching: find.byType(DesktopRowScroller),
      );
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: row, matching: find.byType(Scrollable)).first,
          )
          .position;
      final rowLeft = tester.getTopLeft(row).dx;
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(row));
      await tester.pumpAndSettle();
      final forward = find.descendant(
        of: row,
        matching: find.byIcon(Icons.chevron_right),
      );
      await mouse.moveTo(tester.getCenter(forward));
      await mouse.down(tester.getCenter(forward));
      await mouse.up();
      await tester.pumpAndSettle();
      // 1280 wide: 140 dp posters 12 apart behind 48 dp gutters, in the
      // whole window (the top bar left it all to the page): seven whole
      // ones in view.
      expect(position.pixels, 7 * (140 + 12));
      final lefts = tester
          .widgetList<PosterCard>(
            find.descendant(of: row, matching: find.byType(PosterCard)),
          )
          .map((p) => tester.getTopLeft(find.byWidget(p)).dx - rowLeft);
      expect(lefts, contains(48));
      expect(find.byType(DetailsScreen), findsNothing, reason: 'no poster');
    }, variant: _desktop);
  });

  group('the mouse\'s back button', () {
    testWidgets('goes back a page, and does nothing at a tab\'s first page', (
      tester,
    ) async {
      await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
      final system = _systemCalls(tester);
      await _push(tester, '/home/title/3119279');
      await _push(tester, '/home/title/4328');
      expect(find.byType(DetailsScreen), findsOneWidget);

      await _mouseBack(tester);
      expect(find.byType(DetailsScreen), findsOneWidget, reason: 'the movie');
      await _mouseBack(tester);
      expect(find.byType(DetailsScreen), findsNothing);
      expect(find.byType(PosterCard), findsWidgets, reason: 'Home');

      // Home's first page: nothing, and above all the app doesn't quit.
      await _mouseBack(tester);
      expect(find.byType(PosterCard), findsWidgets);
      expect(system, isNot(contains('SystemNavigator.pop')));
    }, variant: _desktop);

    testWidgets('closes a dialog first', (tester) async {
      await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
      await tapTab(tester, 'Settings');
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await _mouseBack(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SettingsRow), findsWidgets, reason: 'still there');
    }, variant: _desktop);

    testWidgets('leaves the player', (tester) async {
      await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
      await _push(tester, '/home/title/3119279');
      await _push(tester, '/watch/3119279');
      expect(find.byType(PlayerScreen), findsOneWidget);
      await _mouseBack(tester);
      expect(find.byType(PlayerScreen), findsNothing);
      expect(find.byType(DetailsScreen), findsOneWidget);
    }, variant: _desktop);

    testWidgets('the forward button does nothing', (tester) async {
      await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
      await _push(tester, '/home/title/3119279');
      await _mouseBack(tester, button: kForwardMouseButton);
      expect(find.byType(DetailsScreen), findsOneWidget);
    }, variant: _desktop);

    testWidgets('on Android it is left to the system, which sends Back', (
      tester,
    ) async {
      await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
      await _push(tester, '/home/title/3119279');
      await _mouseBack(tester);
      expect(find.byType(DetailsScreen), findsOneWidget, reason: 'no pop');
    });
  });

  group('reading width', () {
    /// The left and right edges of [finder], in the 1920 dp window.
    (double, double) edges(WidgetTester tester, Finder finder) {
      final r = tester.getRect(finder);
      return (r.left, r.right);
    }

    for (final arabic in [false, true]) {
      final name = arabic ? 'ar' : 'en';
      testWidgets('Downloads rows are at most 900 wide, at the start ($name)', (
        tester,
      ) async {
        await pumpApp(
          tester,
          store: MemoryPreferenceStore({
            PreferenceKeys.language: arabic ? 'ar' : 'en',
          }),
          downloads: MemoryDownloadStore([_download('a'), _download('b')]),
          width: 1920,
          height: 1080,
          devicePixelRatio: 1,
        );
        await tapTab(tester, arabic ? 'التنزيلات' : 'Downloads');
        final row = find.byWidgetPredicate(
          (w) => w is Material && w.color == MarqueeColors.booth,
        );
        expect(row, findsWidgets);
        final (left, right) = edges(tester, row.first);
        expect(right - left, MarqueeSpace.readingWidth);
        // The gutter from the window's start edge (the top bar left the
        // page the whole width).
        if (arabic) {
          expect(right, 1920 - 48);
        } else {
          expect(left, 48);
        }
      }, variant: _desktop);
    }

    testWidgets('a phone keeps the whole width', (tester) async {
      await pumpApp(tester, downloads: MemoryDownloadStore([_download('a')]));
      await tester.tap(findTab('Downloads'));
      await tester.pumpAndSettle();
      final row = find.byWidgetPredicate(
        (w) => w is Material && w.color == MarqueeColors.booth,
      );
      expect(tester.getSize(row.first).width, 390 - 2 * 20);
    });

    testWidgets('Settings is at most 640 wide, and the wheel scrolls it '
        'beside the groups too', (tester) async {
      await pumpApp(tester, width: 1920, height: 600, devicePixelRatio: 1);
      await tapTab(tester, 'Settings');
      final group = find.byType(SettingsGroup).first;
      expect(tester.getSize(group).width, SettingsScreen.maxWidth);
      final list = tester.state<ScrollableState>(find.byType(Scrollable).last);
      expect(list.position.maxScrollExtent, greaterThan(0));
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(1800, 400),
          scrollDelta: Offset(0, 100),
          kind: PointerDeviceKind.mouse,
          device: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(list.position.pixels, 100);
    }, variant: _desktop);

    for (final arabic in [false, true]) {
      final name = arabic ? 'ar' : 'en';
      testWidgets('Settings is centred, its title over it ($name)', (
        tester,
      ) async {
        await pumpApp(
          tester,
          store: MemoryPreferenceStore({
            PreferenceKeys.language: arabic ? 'ar' : 'en',
          }),
          width: 1920,
          height: 1080,
          devicePixelRatio: 1,
        );
        await tapTab(tester, arabic ? 'الإعدادات' : 'Settings');
        const page = Rect.fromLTRB(0, 0, 1920, 1080);
        final group = tester.getRect(find.byType(SettingsGroup).first);
        expect(group.width, SettingsScreen.maxWidth);
        expect(group.center.dx, closeTo(page.center.dx, 0.5));
        // The title starts where the groups do, on the reading side.
        // The page's title, not the bar's tooltip.
        final title = tester.getRect(
          find.descendant(
            of: find.byType(TabPage),
            matching: find.text(arabic ? 'الإعدادات' : 'SETTINGS'),
          ),
        );
        if (arabic) {
          expect(title.right, closeTo(group.right, 0.5));
        } else {
          expect(title.left, closeTo(group.left, 0.5));
        }
      }, variant: _desktop);
    }

    testWidgets('a Settings value sits against its chevron, at the row end', (
      tester,
    ) async {
      await pumpApp(tester, width: 1920, height: 1080, devicePixelRatio: 1);
      await tester.tap(find.byIcon(Icons.settings_outlined).first);
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text('Language'),
        matching: find.byType(SettingsRow),
      );
      final value = tester.getRect(
        find.descendant(of: row, matching: find.text('English')),
      );
      final chevron = tester.getRect(
        find.descendant(of: row, matching: find.byIcon(Icons.chevron_right)),
      );
      expect(chevron.left - value.right, MarqueeSpace.s);
      // Not in the middle of the row with space after the chevron.
      expect(tester.getRect(row).right - chevron.right, MarqueeSpace.l);
    }, variant: _desktop);

    testWidgets('Details: the synopsis at most 500 (580 in the wide header), '
        'the episodes 900', (tester) async {
      await pumpApp(tester, width: 1100, height: 800, devicePixelRatio: 1);
      await _push(tester, '/home/title/4328');
      final narrow = find.byWidgetPredicate(
        (w) =>
            w is ConstrainedBox &&
            w.constraints.maxWidth == MarqueeSpace.measure,
      );
      expect(narrow, findsOneWidget);
      expect(
        tester.getSize(narrow).width,
        lessThanOrEqualTo(MarqueeSpace.measure),
      );

      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, width: 1920, height: 1080, devicePixelRatio: 1);
      await _push(tester, '/home/title/4328');
      final synopsis = find.byWidgetPredicate(
        (w) =>
            w is ConstrainedBox &&
            w.constraints.maxWidth == MarqueeSpace.measureLarge,
      );
      expect(synopsis, findsOneWidget);
      expect(
        tester.getSize(synopsis).width,
        lessThanOrEqualTo(MarqueeSpace.measureLarge),
      );
      final episodes = find.text('EPISODES');
      expect(episodes, findsOneWidget);
      // The episode list's column: its header runs its whole width.
      final column = find
          .ancestor(of: episodes, matching: find.byType(Column))
          .first;
      expect(tester.getSize(column).width, MarqueeSpace.readingWidth);
    }, variant: _desktop);

    testWidgets('the Activity log at most 900', (tester) async {
      for (var i = 0; i < 5; i++) {
        EventLog.instance.record('net', 'a line that is long enough ' * 8);
      }
      await pumpApp(tester, width: 1920, height: 1080, devicePixelRatio: 1);
      await _push(tester, '/settings/log');
      expect(find.byType(ActivityLogScreen), findsOneWidget);
      final line = find.byType(LogEntryLine).first;
      expect(tester.getSize(line).width, MarqueeSpace.readingWidth);
    }, variant: _desktop);
  });
}
