// The top bar on desktop windows and tablets (DESIGN.md §5, the owner's
// choice A, 2026-12-08): where it sits and what it shows, every state of
// its tabs and buttons, Search in the bar, how it gives up room in a
// narrow window or at a big text size, the downloads ring, sliding away on
// scroll, tablets, Arabic and screen readers.

import 'dart:io';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/brand/cinemakom_mark.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/shell/top_bar.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/widgets/pressable.dart';
import 'package:cinemakom/app/theme/marquee_text.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/features/downloads/download_flow.dart';
import 'package:cinemakom/features/search/search_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

final _bar = find.byType(TopBar);
final _field = find.byKey(const ValueKey('top-bar-search'));

late Directory _dir;

Download _download(
  String id, {
  DownloadStatus status = DownloadStatus.complete,
  int total = 1000,
  int done = 0,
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
    totalBytes: total,
    downloadedBytes: done,
    addedAt: DateTime(2026, 11, 19),
  );
}

Future<void> _desktopApp(
  WidgetTester tester, {
  double width = 1280,
  double height = 800,
  String language = 'en',
  MemoryDownloadStore? downloads,
  MemoryPreferenceStore? store,
}) => pumpApp(
  tester,
  width: width,
  height: height,
  devicePixelRatio: 1,
  downloads: downloads,
  store: store ?? MemoryPreferenceStore({PreferenceKeys.language: language}),
);

String _location(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

Future<void> _go(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(location);
  await tester.pumpAndSettle();
}

/// A text tab's pill colour and its name's colour.
Color _fill(WidgetTester tester, String tab) =>
    (tester
                .widget<Ink>(
                  find.descendant(of: findTab(tab), matching: find.byType(Ink)),
                )
                .decoration!
            as ShapeDecoration)
        .color!;

Color _ink(WidgetTester tester, String tab) {
  final text = find.descendant(of: findTab(tab), matching: find.byType(Text));
  if (text.evaluate().isNotEmpty) {
    return tester.widget<Text>(text.first).style!.color!;
  }
  return tester
      .widget<Icon>(
        find.descendant(of: findTab(tab), matching: find.byType(Icon)),
      )
      .color!;
}

BorderSide _buttonBorder(WidgetTester tester, String tab) =>
    ((tester
                        .widget<Ink>(
                          find.descendant(
                            of: findTab(tab),
                            matching: find.byType(Ink),
                          ),
                        )
                        .decoration!
                    as ShapeDecoration)
                .shape
            as RoundedSuperellipseBorder)
        .side;

Color _fieldBorder(WidgetTester tester) =>
    (tester.widget<TextField>(_field).decoration!.enabledBorder!
            as OutlineInputBorder)
        .borderSide
        .color;

/// Whether the bar shows: slid in (its bottom at 76) or away (at 0).
bool _shown(WidgetTester tester) {
  final bottom = tester.getRect(_bar).bottom;
  expect(bottom == TopBar.height || bottom == 0, isTrue, reason: '$bottom');
  return bottom == TopBar.height;
}

Future<void> _wheel(WidgetTester tester, double dy) async {
  await tester.sendEventToBinding(
    PointerScrollEvent(
      position: const Offset(640, 500),
      scrollDelta: Offset(0, dy),
      kind: PointerDeviceKind.mouse,
    ),
  );
  await tester.pumpAndSettle();
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: const Offset(1, 799));
  addTearDown(g.removePointer);
  return g;
}

void main() {
  // The real fonts: whether the names fit is the point of some tests.
  setUpAll(() async {
    Future<ByteData> bytes(String file) async =>
        ByteData.sublistView(await File('assets/fonts/$file').readAsBytes());
    for (final (family, files) in [
      (MarqueeFonts.ui, ['IBMPlexSans-Variable.ttf']),
      (
        MarqueeFonts.uiArabic,
        [
          'IBMPlexSansArabic-Regular.ttf',
          'IBMPlexSansArabic-Medium.ttf',
          'IBMPlexSansArabic-SemiBold.ttf',
        ],
      ),
      (MarqueeFonts.display, ['BigShouldersDisplay-Variable.ttf']),
      (MarqueeFonts.displayArabic, ['ReemKufi-Variable.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(bytes(f));
      }
      await loader.load();
    }
  });
  setUp(() => _dir = Directory.systemTemp.createTempSync('top-bar'));
  tearDown(() => _dir.deleteSync(recursive: true));

  group('the bar', () {
    testWidgets('76 dp across the top on night, a booth line under it, the '
        'page below', (tester) async {
      await _desktopApp(tester);
      expect(tester.getRect(_bar), const Rect.fromLTWH(0, 0, 1280, 76));
      final material = tester.widget<Material>(
        find.descendant(of: _bar, matching: find.byType(Material)).first,
      );
      expect(material.color, MarqueeColors.night);
      expect((material.shape! as Border).bottom.color, MarqueeColors.booth);
      expect(tester.getRect(pageScroll).top, 76);
    }, variant: _desktop);

    testWidgets('the logo, Home · Library · Downloads, then Search and '
        'Settings at the end, inside the gutters', (tester) async {
      await _desktopApp(tester, width: 1440, height: 900);
      final logo = tester.getRect(
        find.descendant(of: _bar, matching: find.byType(CinemakomLogo)),
      );
      final home = tester.getRect(findTab('Home'));
      final library = tester.getRect(findTab('Library'));
      final downloads = tester.getRect(findTab('Downloads'));
      final field = tester.getRect(_field);
      final settings = tester.getRect(findTab('Settings'));
      expect(logo.left, 48);
      expect(home.left, logo.right + 32);
      expect(library.left, home.right + 4);
      expect(downloads.left, library.right + 4);
      expect(field.width, TopBar.maxFieldWidth);
      expect(settings.left, field.right + 12);
      expect(settings.right, 1440 - 48);
      for (final r in [home, library, downloads, field, settings]) {
        expect(r.height, 40);
        expect(r.center.dy, 38);
      }
      expect(settings.width, 40);
    }, variant: _desktop);

    testWidgets('a tab: the current one bulb on boothRaised; hover booth '
        'and cream; press boothRaised; a click goes there', (tester) async {
      await _desktopApp(tester);
      expect(_fill(tester, 'Home'), MarqueeColors.boothRaised);
      expect(_ink(tester, 'Home'), MarqueeColors.bulb);
      expect(_fill(tester, 'Library').a, 0);
      expect(_ink(tester, 'Library'), MarqueeColors.dust);

      final mouse = await _mouse(tester);
      final library = tester.getCenter(findTab('Library'));
      await mouse.moveTo(library);
      await tester.pumpAndSettle();
      expect(_fill(tester, 'Library'), MarqueeColors.booth);
      expect(_ink(tester, 'Library'), MarqueeColors.cream);
      await mouse.down(library);
      await tester.pumpAndSettle();
      expect(_fill(tester, 'Library'), MarqueeColors.boothRaised);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(_location(tester), '/library');
      expect(_ink(tester, 'Library'), MarqueeColors.bulb);
      expect(_ink(tester, 'Home'), MarqueeColors.dust);
      expect(_fill(tester, 'Home').a, 0);
    }, variant: _desktop);

    testWidgets('Settings: a round booth button; hover boothRaised and '
        'cream; current bulb with a velvetStrong border', (tester) async {
      await _desktopApp(tester);
      expect(_fill(tester, 'Settings'), MarqueeColors.booth);
      expect(_ink(tester, 'Settings'), MarqueeColors.dust);
      expect(_buttonBorder(tester, 'Settings').color, MarqueeColors.velvet);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(findTab('Settings')));
      await tester.pumpAndSettle();
      expect(_fill(tester, 'Settings'), MarqueeColors.boothRaised);
      expect(_ink(tester, 'Settings'), MarqueeColors.cream);
      await tester.tap(findTab('Settings'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_location(tester), '/settings');
      expect(_ink(tester, 'Settings'), MarqueeColors.bulb);
      expect(
        _buttonBorder(tester, 'Settings').color,
        MarqueeColors.velvetStrong,
      );
    }, variant: _desktop);

    testWidgets('screen readers hear five tabs and which one is current', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _desktopApp(tester);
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
        tester.getSemantics(findTab('Library')).label,
        'Library\nTab 3 of 5',
      );
      expect(
        tester.getSemantics(findTab('Settings')).label,
        'Settings\nTab 5 of 5',
      );
      handle.dispose();
    }, variant: _desktop);

    testWidgets('Arabic mirrors it: the logo at the right, Settings at the '
        'left', (tester) async {
      await _desktopApp(tester, language: 'ar');
      final logo = tester.getRect(
        find.descendant(of: _bar, matching: find.byType(CinemakomLogo)),
      );
      expect(logo.right, 1280 - 48);
      final home = tester.getRect(findTab('الرئيسية'));
      final library = tester.getRect(findTab('مكتبتي'));
      expect(home.right, logo.left - 32);
      expect(library.right, home.left - 4);
      expect(tester.getRect(findTab('الإعدادات')).left, 48);
      expect(tester.getRect(_field).right, lessThan(library.left));
    }, variant: _desktop);
  });

  group('Search in the bar', () {
    testWidgets('a click opens Search, which has no field of its own; the '
        'border is bulb while Search is current', (tester) async {
      await _desktopApp(tester);
      expect(_fieldBorder(tester), MarqueeColors.velvet);
      await tester.tap(_field, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_location(tester), '/search');
      expect(find.byType(SearchScreen), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget, reason: 'the bar only');
      expect(_fieldBorder(tester), MarqueeColors.bulb);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TopBar>(),
        isNotNull,
        reason: 'the field keeps the focus as Search comes in',
      );
    }, variant: _desktop);

    testWidgets('typing on any tab shows the results; Enter remembers the '
        'search; ✕ clears it', (tester) async {
      final store = MemoryPreferenceStore({PreferenceKeys.language: 'en'});
      await _desktopApp(tester, store: store);
      await tapTab(tester, 'Library');
      await tester.enterText(_field, 'batman');
      await tester.pump(searchDebounce);
      await tester.pumpAndSettle();
      expect(_location(tester), '/search');
      expect(find.text('The Batman'), findsWidgets);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(store.getString(PreferenceKeys.searchHistory), '["batman"]');

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field).controller!.text, '');
      expect(find.text('The Batman'), findsNothing);
    }, variant: _desktop);

    testWidgets('the / key hint shows until the field has the focus', (
      tester,
    ) async {
      await _desktopApp(tester);
      final hint = find.descendant(of: _bar, matching: find.text('/'));
      expect(hint, findsOneWidget);
      await tester.tap(_field, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(hint, findsNothing);
    }, variant: _desktop);

    testWidgets('with text in the field, ✕ is no Tab stop: the field, then '
        'Settings', (tester) async {
      await _desktopApp(tester);
      await tester.enterText(_field, 'tenet');
      await tester.pump(searchDebounce);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Clear search'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<Pressable>()
            ?.label,
        startsWith('Settings\n'),
      );
    }, variant: _desktop);

    testWidgets('another tab takes the focus out of the field', (tester) async {
      await _desktopApp(tester);
      await tester.tap(_field, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tapTab(tester, 'Downloads');
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TopBar>(),
        isNull,
      );
    }, variant: _desktop);

    testWidgets('a narrow window: Search is a round button and the page has '
        'its own field', (tester) async {
      await _desktopApp(tester, width: 640, height: 700);
      expect(_field, findsNothing);
      await tapTab(tester, 'Search');
      expect(_location(tester), '/search');
      final field = find.descendant(
        of: find.byType(SearchScreen),
        matching: find.byType(TextField),
      );
      expect(field, findsOneWidget);
      expect(_ink(tester, 'Search'), MarqueeColors.bulb);
    }, variant: _desktop);
  });

  group('room', () {
    testWidgets('what shows as the window narrows', (tester) async {
      Future<TopBarPlan> at(double width, String language) async {
        await tester.pumpWidget(const SizedBox()); // A fresh app.
        await _desktopApp(tester, width: width, language: language);
        return topBarPlan(tester.element(_bar));
      }

      var plan = await at(1024, 'en');
      expect((plan.names, plan.searchField), (true, true));
      plan = await at(800, 'en');
      expect((plan.logo, plan.names, plan.searchField), (true, false, true));
      plan = await at(640, 'en');
      expect(
        (plan.logo, plan.searchField, plan.shrinkTabs),
        (true, false, false),
      );
      expect(find.byType(CinemakomMark), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('from 600 to 1920 dp everything fits, in order, inside '
            'the gutters ($language, ${scale}x text)', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          for (final width in const [
            600.0,
            640.0,
            720.0,
            800.0,
            900.0,
            1024.0,
            1280.0,
            1920.0,
          ]) {
            await tester.pumpWidget(const SizedBox());
            await _desktopApp(tester, width: width, language: language);
            expect(tester.takeException(), isNull, reason: '$width');
            final row = find
                .descendant(of: _bar, matching: find.byType(Row))
                .first;
            final parts = tester
                .renderObject<RenderFlex>(row)
                .getChildrenAsList()
                .where((c) => c.size.width > 0)
                .map((c) => c.localToGlobal(Offset.zero) & c.size)
                .toList();
            final gutter = width >= 1200 ? 48.0 : 32.0;
            final rtl = language == 'ar';
            final ordered = rtl ? parts.reversed.toList() : parts;
            expect(ordered.first.left, greaterThanOrEqualTo(gutter - 0.01));
            expect(
              ordered.last.right,
              lessThanOrEqualTo(width - gutter + 0.01),
            );
            for (var i = 1; i < ordered.length; i++) {
              expect(
                ordered[i].left,
                greaterThanOrEqualTo(ordered[i - 1].right - 0.01),
                reason: '$width: part $i overlaps',
              );
            }
            final bar = tester.getRect(_bar);
            for (final tab in ['Home', 'Settings']) {
              final name = language == 'ar'
                  ? (tab == 'Home' ? 'الرئيسية' : 'الإعدادات')
                  : tab;
              final r = tester.getRect(findTab(name));
              expect(bar.contains(r.center), isTrue, reason: '$width $tab');
            }
          }
        }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
      }
    }
  });

  group('downloads', () {
    testWidgets('a running download puts a ring on Downloads; screen '
        'readers hear it', (tester) async {
      final handle = tester.ensureSemantics();
      await _desktopApp(
        tester,
        downloads: MemoryDownloadStore([
          _download('a', status: DownloadStatus.running, done: 250),
        ]),
      );
      final ring = find.descendant(
        of: findTab('Downloads'),
        matching: find.byKey(const ValueKey('top-bar-ring')),
      );
      expect(ring, findsOneWidget);
      expect(tester.getSize(ring), const Size.square(18));
      expect(
        tester.getSemantics(findTab('Downloads')).label,
        'Downloads, Downloading\nTab 4 of 5',
      );
      handle.dispose();
    }, variant: _desktop);

    testWidgets('no ring when nothing downloads', (tester) async {
      await _desktopApp(
        tester,
        downloads: MemoryDownloadStore([
          _download('a'),
          _download('b', status: DownloadStatus.paused, done: 10),
        ]),
      );
      expect(find.byKey(const ValueKey('top-bar-ring')), findsNothing);
    }, variant: _desktop);

    test('the ring: the active downloads together, by bytes', () {
      Download d(
        String id,
        DownloadStatus status, {
        int done = 0,
        int total = 1000,
      }) => Download(
        videoId: id,
        titleId: id,
        title: const LocalizedText(en: 't'),
        quality: '1080p',
        baseDirectory: 'root',
        directory: '/tmp',
        fileName: '$id.mp4',
        status: status,
        totalBytes: total,
        downloadedBytes: done,
        addedAt: DateTime(2026),
      );
      expect(
        activeDownloadsFraction([d('a', DownloadStatus.complete)], {}),
        null,
      );
      // 900 of 3000 bytes: the queued one counts by what it saved.
      expect(
        activeDownloadsFraction(
          [
            d('a', DownloadStatus.running, total: 2000),
            d('b', DownloadStatus.queued, done: 100),
            d('c', DownloadStatus.complete),
          ],
          {'a': const DownloadProgress(fraction: 0.4)},
        ),
        closeTo(0.3, 1e-9),
      );
    });
  });

  group('sliding away', () {
    testWidgets('scrolling down hides it, any scroll up brings it back, and '
        'the page gets the room', (tester) async {
      await _desktopApp(tester);
      expect(_shown(tester), isTrue);
      await _wheel(tester, 300);
      expect(_shown(tester), isFalse);
      expect(tester.getRect(pageScroll).top, 0);
      await _wheel(tester, -40);
      expect(_shown(tester), isTrue);
      expect(tester.getRect(pageScroll).top, 76);
    }, variant: _desktop);

    testWidgets('near the top it stays', (tester) async {
      await _desktopApp(tester);
      await _wheel(tester, 60);
      expect(_shown(tester), isTrue);
    }, variant: _desktop);

    testWidgets('it holds still at the end of the page', (tester) async {
      await _desktopApp(tester);
      for (var i = 0; i < 40; i++) {
        await _wheel(tester, 400);
      }
      expect(_shown(tester), isFalse);
      final position = tester.state<ScrollableState>(pageScroll).position;
      expect(position.pixels, position.maxScrollExtent);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(_shown(tester), isFalse);
      }
    }, variant: _desktop);

    testWidgets('a page too short to bring it back keeps it', (tester) async {
      await _desktopApp(tester, height: 900);
      await tapTab(tester, 'Settings');
      final position = tester.state<ScrollableState>(pageScroll).position;
      expect(position.maxScrollExtent, lessThan(3 * TopBar.height));
      await _wheel(tester, 400);
      expect(_shown(tester), isTrue);
    }, variant: _desktop);

    testWidgets('it comes back for the keyboard, a tab key and a new page', (
      tester,
    ) async {
      await _desktopApp(tester);
      await _wheel(tester, 300);
      expect(_shown(tester), isFalse);
      // Tab: nothing has the focus yet, so the bar's first tab.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_shown(tester), isTrue);

      await _wheel(tester, 300);
      expect(_shown(tester), isFalse);
      await _go(tester, '/home/title/3119279');
      expect(_shown(tester), isTrue);
    }, variant: _desktop);

    testWidgets('no slide with animations off', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _desktopApp(tester);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(640, 500),
          scrollDelta: Offset(0, 300),
          kind: PointerDeviceKind.mouse,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(_shown(tester), isFalse);
    }, variant: _desktop);
  });

  group('tablets', () {
    testWidgets('the same bar under the status bar, 44 dp targets, no key '
        'hint', (tester) async {
      await pumpApp(tester, width: 1024, height: 768);
      tester.view.padding = const FakeViewPadding(top: 24 * 3);
      addTearDown(tester.view.resetPadding);
      await tester.pumpAndSettle();
      final bar = tester.getRect(_bar);
      expect(bar.top, 24);
      for (final tab in ['Home', 'Settings']) {
        expect(tester.getSize(findTab(tab)).height, 44);
      }
      expect(tester.getSize(_field).height, 44);
      expect(find.descendant(of: _bar, matching: find.text('/')), findsNothing);
      // The page starts under the bar: no second status bar gap.
      expect(tester.getRect(pageScroll).top, bar.bottom);
    });
  });
}
