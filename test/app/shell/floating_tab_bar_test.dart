// The phone's floating tab bar (DESIGN.md §5, owner's decisions
// 2026-12-08): where it sits, what it shows, the downloads dot, a phone held
// sideways, the system's navigation bar, big text, and every page's end
// scrolling clear of it (the page runs on under the bar).

import 'dart:io';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/shell/floating_tab_bar.dart';
import 'package:cinemakom/app/shell/liquid_glass.dart';
import 'package:cinemakom/app/shell/top_bar.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/platform/platform_info.dart';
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

/// The pill behind the current tab.
final _pill = find.byKey(const ValueKey('tab-pill'));

/// The colour of [tab]'s icon.
Color? _iconColor(WidgetTester tester, String tab) => tester
    .widget<Icon>(
      find.descendant(of: findTab(tab), matching: find.byType(Icon)),
    )
    .color;

/// Where each tab's icon is.
List<Offset> _icons(WidgetTester tester, List<String> tabs) => [
  for (final tab in tabs)
    tester.getCenter(
      find.descendant(of: findTab(tab), matching: find.byType(Icon)),
    ),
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
    final shape = material.shape! as RoundedSuperellipseBorder;
    expect(shape.side.color, MarqueeColors.velvetStrong);
    // The top light: a 1 dp rimLight stroke inside the upper half.
    expect(
      find.byKey(const ValueKey('tab-top-light')),
      paints
        ..clipRect(rect: Rect.fromLTWH(0, 0, bar.width, bar.height / 2))
        ..path(
          color: MarqueeColors.rimLight,
          style: PaintingStyle.stroke,
          strokeWidth: 1,
        ),
    );
    expect(shape.borderRadius, const BorderRadius.all(Radius.circular(32)));
    // The pill and its focus ring: continuous corners too.
    final pill = tester.widget<DecoratedBox>(_pill).decoration;
    expect(
      (pill as ShapeDecoration).shape,
      FloatingTabBar.pillShape.copyWith(
        side: const BorderSide(color: MarqueeColors.bulbEdge),
      ),
    );
    // Five equal slots across the capsule, each a whole touch target.
    final slots = [for (final tab in _tabs) tester.getRect(findTab(tab))];
    for (final r in slots) {
      expect(r.width, moreOrLessEquals((390 - 32 - 8) / 5));
      expect(r.height, 64);
    }
    expect(slots.first.left, bar.left + 4);
    expect(slots.last.right, bar.right - 4);
  });

  for (final (name, width, height, language) in [
    ('a 360 dp phone', 360.0, 804.0, 'en'),
    ('a 430 dp phone', 430.0, 932.0, 'en'),
    ('a phone held sideways', 844.0, 390.0, 'en'),
    ('Arabic', 390.0, 844.0, 'ar'),
  ]) {
    testWidgets('the pill is 8 dp from the capsule on every side ($name)', (
      tester,
    ) async {
      // Concentric with the capsule: radius 24 in 32, an even 8 dp around
      // it at the first and last tab (owner, 2026-12-08).
      await pumpApp(
        tester,
        width: width,
        height: height,
        store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      );
      final tabs = language == 'ar' ? _tabsAr : _tabs;
      final bar = tester.getRect(_capsule);
      for (final tab in [tabs.first, tabs.last]) {
        await tapTab(tester, tab);
        final pill = tester.getRect(_pill);
        expect(pill.top - bar.top, 8, reason: '$tab top');
        expect(bar.bottom - pill.bottom, 8, reason: '$tab bottom');
        final outer = (tab == tabs.first) == (language == 'en')
            ? pill.left - bar.left
            : bar.right - pill.right;
        expect(outer, moreOrLessEquals(8), reason: '$tab end');
        expect(pill.height / 2, 24);
        expect(bar.height / 2, 32);
      }
    });
  }

  testWidgets('no names, only icons; a tap switches tabs', (tester) async {
    await pumpApp(tester);
    expect(
      find.descendant(
        of: find.byType(FloatingTabBar),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    for (final (tab, title) in [
      ('Search', 'SEARCH'),
      ('Library', 'LIBRARY'),
      ('Downloads', 'DOWNLOADS'),
      ('Settings', 'SETTINGS'),
    ]) {
      await tapTab(tester, tab);
      expect(find.text(title), findsOneWidget, reason: tab);
    }
    await tapTab(tester, 'Home');
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the current icon is bulb on a bulbGlow pill, 48 tall', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(_iconColor(tester, 'Home'), MarqueeColors.bulb);
    for (final tab in _tabs.skip(1)) {
      expect(_iconColor(tester, tab), MarqueeColors.dust, reason: tab);
    }
    final pill = tester.getRect(_pill);
    // 390 dp: each slot is 70, the pill 8 narrower.
    expect(pill.width, moreOrLessEquals(62));
    expect(pill.height, 48);
    expect(pill.center, tester.getCenter(findTab('Home')));
    final box = tester.widget<DecoratedBox>(_pill);
    final decoration = box.decoration as ShapeDecoration;
    expect(decoration.color, MarqueeColors.bulbGlow);
    expect(
      (decoration.shape as OutlinedBorder).side,
      const BorderSide(color: MarqueeColors.bulbEdge),
    );
  });

  testWidgets('the current icon is filled', (tester) async {
    await pumpApp(tester);
    IconData? glyph(String tab) => tester
        .widget<Icon>(
          find.descendant(of: findTab(tab), matching: find.byType(Icon)),
        )
        .icon;
    expect(glyph('Home'), Icons.home);
    expect(glyph('Library'), Icons.video_library_outlined);
    expect(glyph('Settings'), Icons.settings_outlined);

    await tapTab(tester, 'Library');
    expect(glyph('Library'), Icons.video_library);
    expect(glyph('Home'), Icons.home_outlined);
  });

  testWidgets('the pill glides to the next tab; the icons never move', (
    tester,
  ) async {
    await pumpApp(tester);
    final icons = _icons(tester, _tabs);
    final from = tester.getCenter(_pill).dx;
    final to = tester.getCenter(findTab('Settings')).dx;
    await tester.tap(findTab('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.getCenter(_pill).dx;
    expect(mid, greaterThan(from));
    expect(mid, lessThan(to));
    expect(_icons(tester, _tabs), icons);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getCenter(_pill).dx, to);
    expect(_iconColor(tester, 'Settings'), MarqueeColors.bulb);
    expect(_iconColor(tester, 'Home'), MarqueeColors.dust);
    expect(_icons(tester, _tabs), icons);
    await tester.pumpAndSettle();
  });

  testWidgets('no glide when the system turns animations off', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester);
    await tester.tap(findTab('Settings'));
    await tester.pump();
    await tester.pump();
    expect(
      tester.getCenter(_pill).dx,
      tester.getCenter(findTab('Settings')).dx,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a tap draws no ripple: the pill is the answer', (tester) async {
    await pumpApp(tester);
    final wells = find.descendant(
      of: find.byType(FloatingTabBar),
      matching: find.byType(InkWell),
    );
    expect(wells, findsNWidgets(5));
    for (final w in tester.widgetList<InkWell>(wells)) {
      expect(w.splashFactory, NoSplash.splashFactory);
      expect(w.highlightColor, Colors.transparent);
    }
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
    expect(find.byType(TopBar), findsNothing);
    final bar = tester.getRect(_capsule);
    expect(bar.width, FloatingTabBar.maxWidth);
    expect(bar.center.dx, 844 / 2);
    expect(bar.bottom, 390 - 12);
    await tapTab(tester, 'Settings');
    expect(find.text('Language'), findsWidgets);
  });

  testWidgets('a tablet has the top bar instead', (tester) async {
    await pumpApp(tester, width: 1024, height: 768);
    expect(find.byType(FloatingTabBar), findsNothing);
    expect(find.byType(TopBar), findsOneWidget);
  });

  testWidgets('a small phone at 2× text: the slots still fit', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, width: 360, height: 740);
    final bar = tester.getRect(_capsule);
    for (final tab in _tabs) {
      final r = tester.getRect(findTab(tab));
      expect(r.left >= bar.left && r.right <= bar.right, isTrue, reason: tab);
    }
    // 360 dp: each slot is 64, the pill 8 narrower.
    expect(tester.getSize(_pill).width, moreOrLessEquals(56));
  });

  testWidgets('Arabic puts Home at the right', (tester) async {
    await pumpApp(
      tester,
      store: MemoryPreferenceStore({PreferenceKeys.language: 'ar'}),
    );
    final slots = [for (final tab in _tabsAr) tester.getRect(findTab(tab))];
    for (var i = 1; i < slots.length; i++) {
      expect(slots[i].left, lessThan(slots[i - 1].left), reason: _tabsAr[i]);
    }
    // The pill on Home, at the right.
    expect(tester.getCenter(_pill), tester.getCenter(findTab(_tabsAr.first)));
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

  for (final available in [true, false]) {
    testWidgets(
      'iPhone ${available ? 'with' : 'without'} Liquid Glass',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        debugHasLiquidGlassOverride = available;
        addTearDown(() => debugHasLiquidGlassOverride = null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          (call) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform_views,
            null,
          ),
        );
        await pumpApp(tester);

        // Without the glass the capsule must be solid, never see-through.
        expect(
          find.byType(LiquidGlass),
          available ? findsOneWidget : findsNothing,
        );
        final fill = tester.widget<Material>(_capsule).color!;
        expect(fill.a, available ? 0 : 1);

        // The glass takes no taps.
        await tester.tap(findTab('Settings'));
        await tester.pumpAndSettle();
        expect(_iconColor(tester, 'Settings'), MarqueePalette.marquee.bulb);
      },
    );
  }
}
