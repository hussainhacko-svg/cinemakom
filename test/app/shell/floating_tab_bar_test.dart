// The phone's floating tab bar (DESIGN.md §5, owner's decisions
// 2026-12-08): where it sits, what it shows, the downloads dot, a phone held
// sideways, the system's navigation bar, big text, and every page's end
// scrolling clear of it (the page runs on under the bar).

import 'dart:io';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/shell/floating_tab_bar.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/theme/marquee_text.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/features/home/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

const _tabs = ['Home', 'Search', 'Library', 'Downloads', 'Settings'];
const _tabsAr = ['الرئيسية', 'البحث', 'مكتبتي', 'التنزيلات', 'الإعدادات'];

/// The capsule: the bar's own Material.
final _capsule = find.descendant(
  of: find.byType(FloatingTabBar),
  matching: find.byType(Material),
);

final _dot = find.byKey(const ValueKey('tab-busy-dot'));

late Directory _dir;

Download _download(
  String id, {
  DownloadStatus status = DownloadStatus.complete,
}) {
  File('${_dir.path}/$id.mp4').writeAsBytesSync(const [0]);
  return Download(
    videoId: id,
    titleId: id,
    title: LocalizedText(en: 'Title $id'),
    kind: VideoKind.movies,
    quality: '1080p',
    baseDirectory: 'root',
    directory: _dir.path,
    fileName: '$id.mp4',
    status: status,
    totalBytes: 1024 * 1024 * 1024,
    downloadedBytes: status == DownloadStatus.complete ? 0 : 1024,
    addedAt: DateTime(2026, 11, 19),
  );
}

Future<void> _push(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(location);
  await tester.pumpAndSettle();
}

/// The names the tabs show: only the current one shows its name.
List<String> _shownNames(WidgetTester tester) => [
  for (final e
      in find
          .descendant(
            of: find.byType(FloatingTabBar),
            matching: find.byType(Text),
          )
          .evaluate())
    (e.widget as Text).data!,
];

/// Scrolls every vertical list on screen to its end, then checks that no
/// text of the page is under the bar: the page's end leaves room for it.
Future<void> _expectEndClear(WidgetTester tester, String page) async {
  // A lazy list only estimates its length, so jump until the end holds.
  for (var round = 0; round < 10; round++) {
    var moved = false;
    for (final e
        in find
            .byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            )
            .evaluate()) {
      final p = ((e as StatefulElement).state as ScrollableState).position;
      if (p.pixels < p.maxScrollExtent) {
        p.jumpTo(p.maxScrollExtent);
        moved = true;
      }
    }
    await tester.pumpAndSettle();
    if (!moved) break;
  }
  final bar = tester.getRect(_capsule);
  final inBar = find
      .descendant(of: find.byType(FloatingTabBar), matching: find.byType(Text))
      .evaluate()
      .toSet();
  final under = [
    for (final e in find.byType(Text).evaluate())
      if (!inBar.contains(e) &&
          tester.getRect(find.byElementPredicate((x) => x == e)).overlaps(bar))
        (e.widget as Text).data ?? '(rich text)',
  ];
  expect(under, isEmpty, reason: '$page: text left under the bar at its end');
}

void main() {
  // The real fonts: the test font draws every letter a square, so whether
  // a name fits proves nothing with it.
  setUpAll(() async {
    Future<ByteData> bytes(String file) async =>
        ByteData.sublistView(await File('assets/fonts/$file').readAsBytes());
    await (FontLoader(
      MarqueeFonts.ui,
    )..addFont(bytes('IBMPlexSans-Variable.ttf'))).load();
    await (FontLoader(MarqueeFonts.uiArabic)
          ..addFont(bytes('IBMPlexSansArabic-Regular.ttf'))
          ..addFont(bytes('IBMPlexSansArabic-Medium.ttf'))
          ..addFont(bytes('IBMPlexSansArabic-SemiBold.ttf')))
        .load();
  });
  setUp(() => _dir = Directory.systemTemp.createTempSync('floating-bar'));
  tearDown(() => _dir.deleteSync(recursive: true));

  testWidgets('floats 16 dp in from the sides and 12 dp above the bottom', (
    tester,
  ) async {
    await pumpApp(tester);
    final bar = tester.getRect(_capsule);
    expect(bar, const Rect.fromLTRB(16, 844 - 12 - 64, 390 - 16, 844 - 12));
    final material = tester.widget<Material>(_capsule);
    expect(material.color, MarqueeColors.booth);
    expect((material.shape! as StadiumBorder).side.color, MarqueeColors.velvet);
    // Every tab is at least 44 wide and 48 tall, inside the capsule.
    for (final tab in _tabs) {
      final r = tester.getRect(findTab(tab));
      expect(r.height, greaterThanOrEqualTo(48), reason: tab);
      expect(r.width, greaterThanOrEqualTo(44), reason: tab);
      expect(bar.contains(r.center), isTrue, reason: tab);
    }
  });

  testWidgets('only the current tab shows its name; a tap switches tabs', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(_shownNames(tester), ['Home']);
    for (final (tab, title) in [
      ('Search', 'SEARCH'),
      ('Library', 'LIBRARY'),
      ('Downloads', 'DOWNLOADS'),
      ('Settings', 'SETTINGS'),
    ]) {
      await tapTab(tester, tab);
      expect(_shownNames(tester), [tab]);
      expect(find.text(title), findsOneWidget, reason: tab);
    }
    await tapTab(tester, 'Home');
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('changing tabs animates: one name folds as the other unfolds', (
    tester,
  ) async {
    await pumpApp(tester);
    final home = tester.getRect(findTab('Home'));
    final settings = tester.getRect(findTab('Settings'));
    await tester.tap(findTab('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // Halfway: both names show part of their width, and the tabs are on
    // their way.
    expect(_shownNames(tester), ['Home', 'Settings']);
    final midHome = tester.getRect(findTab('Home'));
    final midSettings = tester.getRect(findTab('Settings'));
    expect(midHome.width, lessThan(home.width));
    expect(midHome.width, greaterThan(44));
    expect(midSettings.width, greaterThan(settings.width));
    // Never wider than the bar on the way.
    final bar = tester.getRect(_capsule);
    expect(midSettings.right, lessThanOrEqualTo(bar.right));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_shownNames(tester), ['Settings']);
    expect(tester.getRect(findTab('Home')).width, 44);
    await tester.pumpAndSettle();
  });

  testWidgets('no animation when the system turns animations off', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester);
    await tester.tap(findTab('Settings'));
    await tester.pump();
    await tester.pump();
    expect(_shownNames(tester), ['Settings']);
    await tester.pumpAndSettle();
  });

  testWidgets('the current tab is a boothRaised pill in bulb', (tester) async {
    await pumpApp(tester);
    final label = tester.widget<Text>(
      find.descendant(
        of: find.byType(FloatingTabBar),
        matching: find.text('Home'),
      ),
    );
    expect(label.style!.color, MarqueeColors.bulb);
    final ink = tester.widget<Ink>(
      find.ancestor(of: find.text('Home'), matching: find.byType(Ink)),
    );
    expect(
      (ink.decoration! as ShapeDecoration).color,
      MarqueeColors.boothRaised,
    );
    final icon = tester.widget<Icon>(
      find.descendant(of: findTab('Search'), matching: find.byType(Icon)),
    );
    expect(icon.color, MarqueeColors.dust);
  });

  testWidgets('screen readers hear every tab, and which one is current', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    expect(
      tester.getSemantics(findTab('Home')),
      matchesSemantics(
        label: 'Home\nTab 1 of 5',
        isSelected: true,
        hasSelectedState: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(findTab('Settings')),
      matchesSemantics(
        label: 'Settings\nTab 5 of 5',
        hasSelectedState: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a running download puts a dot on Downloads', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(
      tester,
      downloads: MemoryDownloadStore([
        _download('a', status: DownloadStatus.running),
      ]),
    );
    expect(_dot, findsOneWidget);
    expect(
      tester.getSemantics(findTab('Downloads')).label,
      'Downloads, Downloading\nTab 4 of 5',
    );
    // Not on the Downloads tab itself: the page shows it.
    await tapTab(tester, 'Downloads');
    expect(_dot, findsNothing);
    handle.dispose();
  });

  testWidgets('no dot when nothing is downloading', (tester) async {
    await pumpApp(
      tester,
      downloads: MemoryDownloadStore([
        _download('a'),
        _download('b', status: DownloadStatus.paused),
      ]),
    );
    expect(_dot, findsNothing);
  });

  testWidgets('sits above the system navigation bar', (tester) async {
    await pumpApp(tester);
    tester.view.padding = const FakeViewPadding(bottom: 24 * 3);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    expect(tester.getRect(_capsule).bottom, 844 - 24 - 12);
  });

  testWidgets('a phone held sideways keeps the bar, centred', (tester) async {
    await pumpApp(tester, width: 844, height: 390);
    tester.view.padding = const FakeViewPadding(top: 32 * 3);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    final bar = tester.getRect(_capsule);
    expect(bar.width, FloatingTabBar.maxWidth);
    expect(bar.center.dx, 844 / 2);
    expect(bar.bottom, 390 - 12);
    await tapTab(tester, 'Settings');
    expect(find.text('Language'), findsWidgets);
  });

  testWidgets('a tablet keeps its rail', (tester) async {
    await pumpApp(tester, width: 1024, height: 768);
    expect(find.byType(FloatingTabBar), findsNothing);
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  for (final (language, tabs) in [('en', _tabs), ('ar', _tabsAr)]) {
    testWidgets('on a 360 dp phone every name shows at full size ($language)', (
      tester,
    ) async {
      // "Downloads" was shrunk to fit when the other tabs were 48 wide (seen
      // on the OnePlus, 360 dp, 2026-12-08).
      await pumpApp(
        tester,
        width: 360,
        height: 804,
        store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      );
      for (final tab in tabs) {
        await tapTab(tester, tab);
        final fitted = find.descendant(
          of: find.byType(FloatingTabBar),
          matching: find.byType(FittedBox),
        );
        final name = tester.renderObject<RenderBox>(
          find.descendant(of: fitted, matching: find.text(tab)),
        );
        expect(
          tester.getSize(fitted).width,
          moreOrLessEquals(name.size.width, epsilon: 0.01),
          reason: '$tab is drawn smaller than its size',
        );
      }
    });

    testWidgets('at 2× text every tab fits the bar ($language)', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // A small phone: 360 dp wide.
      await pumpApp(
        tester,
        width: 360,
        height: 740,
        store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      );
      for (final tab in tabs) {
        await tapTab(tester, tab);
        final bar = tester.getRect(_capsule);
        for (final other in tabs) {
          final r = tester.getRect(findTab(other));
          expect(
            r.left >= bar.left && r.right <= bar.right,
            isTrue,
            reason: '$other with $tab current',
          );
        }
        final name = tester.getRect(
          find.descendant(
            of: find.byType(FloatingTabBar),
            matching: find.text(tab),
          ),
        );
        expect(name.width, greaterThan(0), reason: tab);
      }
    });
  }

  testWidgets('Arabic puts Home at the right', (tester) async {
    await pumpApp(
      tester,
      store: MemoryPreferenceStore({PreferenceKeys.language: 'ar'}),
    );
    final home = tester.getRect(findTab('الرئيسية'));
    final settings = tester.getRect(findTab('الإعدادات'));
    expect(home.left, greaterThan(settings.left));
  });

  testWidgets('an empty page is centred in what the bar leaves', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapTab(tester, 'Downloads');
    final message = find.textContaining('you download show up here');
    final area = tester.getRect(
      find.ancestor(of: message, matching: find.byType(Center)).first,
    );
    // The bar and its 12 dp: the message is centred above them.
    expect(area.bottom, 844 - 12 - 64);
  });

  testWidgets('every page scrolls its end clear of the bar', (tester) async {
    final movies = [
      for (var i = 0; i < 14; i++)
        MediaItem(
          id: '${100 + i}',
          title: LocalizedText(en: 'Movie $i'),
          kind: VideoKind.movies,
        ),
    ];
    await pumpApp(
      tester,
      library: MemoryLibraryRepository(const [], movies),
      downloads: MemoryDownloadStore([
        for (var i = 0; i < 14; i++) _download('d$i'),
      ]),
    );
    await _expectEndClear(tester, 'Home');
    for (final tab in ['Search', 'Downloads', 'Settings']) {
      await tapTab(tester, tab);
      await _expectEndClear(tester, tab);
    }
    await tapTab(tester, 'Library');
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    await _expectEndClear(tester, 'Library favorites');
    await tapTab(tester, 'Home');
    await _push(tester, '/home/genre/1');
    await _expectEndClear(tester, 'a genre');
    await _push(tester, '/home/title/3119279');
    await _expectEndClear(tester, 'a movie');
    await _push(tester, '/home/title/4328');
    await _expectEndClear(tester, 'a series');
  });
}
