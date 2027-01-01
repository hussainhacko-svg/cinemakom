// The keyboard on desktop (docs/DESKTOP.md §5.4, K4): the standard keys,
// the Tab order (the bar, then the page), and the focus ring for the
// keyboard only.

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/shell/desktop_keys.dart';
import 'package:cinemakom/app/shell/top_bar.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/widgets/error_view.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/features/details/details_screen.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:cinemakom/features/search/search_screen.dart';
import 'package:cinemakom/features/settings/widgets/settings_group.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixture.dart';
import '../helpers/app_harness.dart';
import '../repositories/fake_api_client.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
  TargetPlatform.macOS,
});

bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

Future<void> _app(
  WidgetTester tester, {
  String language = 'en',
  FakeApiClient? api,
  FakeFullScreen? fullScreen,
  String? downloadFolder,
  double height = 800,
}) => pumpApp(
  tester,
  store: MemoryPreferenceStore({
    PreferenceKeys.language: language,
    PreferenceKeys.downloadFolder: ?downloadFolder,
  }),
  api: api,
  fullScreen: fullScreen,
  width: 1280,
  height: height,
  devicePixelRatio: 1,
);

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)));

String _location(WidgetTester tester) =>
    _container(tester).read(routerProvider).state.uri.toString();

Future<void> _push(WidgetTester tester, String location) async {
  _container(tester).read(routerProvider).push(location);
  await tester.pumpAndSettle();
}

/// Sends [key] with the platform's primary modifier (⌘ on macOS, Ctrl on
/// Linux and Windows); whether something took it.
Future<bool> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  final modifier = _isMac
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  final handled = await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
  return handled;
}

Future<bool> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  final handled = await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
  return handled;
}

Future<bool> _slash(WidgetTester tester) async {
  final handled = await tester.sendKeyEvent(
    LogicalKeyboardKey.slash,
    character: '/',
  );
  await tester.pumpAndSettle();
  return handled;
}

/// Sends the platform's back-arrow shortcut (⌘← on macOS, Alt+← elsewhere).
Future<void> _altLeft(WidgetTester tester) async {
  final modifier = _isMac
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.altLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

BuildContext? get _focused => FocusManager.instance.primaryFocus?.context;

/// Search's field: the top bar's, or the page's in a narrow window.
bool _inSearchField() =>
    DesktopKeys.typing &&
    (_focused!.findAncestorWidgetOfExactType<SearchScreen>() != null ||
        _focused!.findAncestorWidgetOfExactType<TopBar>() != null);

/// Whether the focused item shows [label].
bool _focusShows(String label) => find
    .descendant(
      of: find.byElementPredicate((e) => e == _focused),
      matching: find.text(label),
    )
    .evaluate()
    .isNotEmpty;

bool _inBar() => _focused?.findAncestorWidgetOfExactType<TopBar>() != null;

/// What the focused item is called (its button label).
String _focusLabel() {
  final c = _focused;
  if (c == null) return '';
  final s = c.findAncestorWidgetOfExactType<Semantics>();
  return (s?.properties.label ?? '').replaceAll('\n', ' ');
}

Rect _focusRect(WidgetTester tester) {
  final box = _focused!.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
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
  group('keys', () {
    testWidgets('Ctrl+F and / open Search with the field focused, from the '
        'start and from any tab, its text selected', (tester) async {
      await _app(tester);
      // Nothing clicked or focused yet.
      expect(await _ctrl(tester, LogicalKeyboardKey.keyF), isTrue);
      expect(_location(tester), '/search');
      expect(_inSearchField(), isTrue);
      await tester.enterText(find.byType(TextField), 'tenet');
      await tester.pumpAndSettle();

      await _ctrl(tester, LogicalKeyboardKey.digit1);
      expect(_location(tester), '/home');
      expect(await _slash(tester), isTrue);
      expect(_location(tester), '/search');
      expect(_inSearchField(), isTrue);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.selection.start, 0);
      expect(field.controller!.selection.end, 5);

      // From a page opened in the Search tab: back to the field.
      await _push(tester, '/search/title/3119279');
      expect(find.byType(DetailsScreen), findsOneWidget);
      await _ctrl(tester, LogicalKeyboardKey.keyF);
      expect(find.byType(DetailsScreen), findsNothing);
      expect(_inSearchField(), isTrue);
    }, variant: _desktop);

    group('Esc still works after a tooltip was showing', () {
      Future<void> tooltip(WidgetTester tester) async {
        await _app(tester, height: 1400);
        await _push(tester, '/home/title/4328');
        final button = find.byTooltip('Download episode').hitTestable().first;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(button));
        await tester.pump();
        await tester.pumpAndSettle(const Duration(seconds: 1));
        expect(find.text('Download episode'), findsOneWidget);
      }

      testWidgets('in a tab left with Ctrl+F', (tester) async {
        await tooltip(tester);
        await _ctrl(tester, LogicalKeyboardKey.keyF);
        expect(_location(tester), '/search');
        expect(_inSearchField(), isTrue);
        await _key(tester, LogicalKeyboardKey.escape);
        expect(_inSearchField(), isFalse);
      }, variant: _desktop);

      testWidgets('in a tab left with Ctrl+2', (tester) async {
        await tooltip(tester);
        await _ctrl(tester, LogicalKeyboardKey.digit2);
        expect(_location(tester), '/search');
        await _push(tester, '/search/title/3119279');
        await _key(tester, LogicalKeyboardKey.escape);
        expect(_location(tester), '/search');
      }, variant: _desktop);

      testWidgets('on a page another one opened over', (tester) async {
        await tooltip(tester);
        await _push(tester, '/home/title/3119279');
        await _key(tester, LogicalKeyboardKey.escape);
        expect(_location(tester), '/home/title/4328');
      }, variant: _desktop);
    });

    testWidgets('while typing, / and Ctrl+R are left to the field, and Esc '
        'leaves the field before it goes back', (tester) async {
      await _app(tester);
      final system = _systemCalls(tester);
      await _ctrl(tester, LogicalKeyboardKey.keyF);
      expect(_inSearchField(), isTrue);
      expect(await _slash(tester), isFalse, reason: 'it types a /');
      expect(_inSearchField(), isTrue);
      expect(await _ctrl(tester, LogicalKeyboardKey.keyR), isFalse);

      expect(await _key(tester, LogicalKeyboardKey.escape), isTrue);
      expect(_inSearchField(), isFalse);
      expect(_location(tester), '/search');
      // Search's first page: nothing to go back to, and no quitting.
      await _key(tester, LogicalKeyboardKey.escape);
      expect(_location(tester), '/search');
      expect(system, isNot(contains('SystemNavigator.pop')));
    }, variant: _desktop);

    testWidgets('Ctrl+1–5 open the tabs; the open one goes back to its first '
        'page', (tester) async {
      await _app(tester);
      final tabs = ['/home', '/search', '/library', '/downloads', '/settings'];
      final digits = [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
      ];
      for (var i = tabs.length - 1; i >= 0; i--) {
        await _ctrl(tester, digits[i]);
        expect(_location(tester), tabs[i]);
      }
      await _push(tester, '/home/title/3119279');
      await _ctrl(tester, LogicalKeyboardKey.digit1);
      expect(_location(tester), '/home');
      expect(find.byType(DetailsScreen), findsNothing);
    }, variant: _desktop);

    for (final language in ['en', 'ar']) {
      testWidgets('Esc and Alt+← go back ($language)', (tester) async {
        await _app(tester, language: language);
        final system = _systemCalls(tester);
        await _push(tester, '/home/title/3119279');
        await _push(tester, '/home/title/4328');
        await _key(tester, LogicalKeyboardKey.escape);
        expect(_location(tester), '/home/title/3119279');
        await _altLeft(tester);
        expect(_location(tester), '/home');
        await _altLeft(tester);
        await _key(tester, LogicalKeyboardKey.escape);
        expect(_location(tester), '/home');
        expect(system, isNot(contains('SystemNavigator.pop')));
      }, variant: _desktop);
    }

    testWidgets('Esc closes a dialog first', (tester) async {
      await _app(tester);
      await _push(tester, '/home/genre/1');
      await tester.tap(find.text('Recently added'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(Dialog), findsNothing);
      expect(_location(tester), '/home/genre/1');
    }, variant: _desktop);

    testWidgets('the player keeps its own keys', (tester) async {
      final fullScreen = FakeFullScreen();
      await _app(tester, fullScreen: fullScreen);
      await _push(tester, '/home/title/3119279');
      await _push(tester, '/watch/3119279');
      expect(find.byType(PlayerScreen), findsOneWidget);
      // The tabs' keys don't reach it.
      await _ctrl(tester, LogicalKeyboardKey.digit3);
      expect(find.byType(PlayerScreen), findsOneWidget);
      // F: full screen; Esc: out of it first, then out of the player.
      await _key(tester, LogicalKeyboardKey.keyF);
      expect(fullScreen.isOn, isTrue);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(fullScreen.isOn, isFalse);
      expect(find.byType(PlayerScreen), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(PlayerScreen), findsNothing);
      expect(_location(tester), '/home/title/3119279');
    }, variant: _desktop);

    testWidgets('F5 and Ctrl+R try again what failed on screen, not in a '
        'hidden tab', (tester) async {
      var fail = true;
      final api = fixtureApi([
        FakeApiClient.path(
          'allVideoInfo/',
          (ApiRequest _) => fail ? offline : fixture('video_info_movie'),
        ),
      ]);
      int asked() =>
          api.requests.where((r) => r.path.contains('allVideoInfo/')).length;
      await _app(tester, api: api);
      await _push(tester, '/home/title/3119279');
      expect(find.byType(ErrorView), findsOneWidget);
      final before = asked();

      // In the Library tab, the Home tab's error is out of sight.
      await _ctrl(tester, LogicalKeyboardKey.digit3);
      expect(await _key(tester, LogicalKeyboardKey.f5), isFalse);
      expect(asked(), before);

      await tapTab(tester, 'Home');
      expect(find.byType(ErrorView), findsOneWidget);
      expect(await _key(tester, LogicalKeyboardKey.f5), isTrue);
      expect(asked(), before + 1);
      expect(find.byType(ErrorView), findsOneWidget, reason: 'still failing');

      fail = false;
      expect(await _ctrl(tester, LogicalKeyboardKey.keyR), isTrue);
      expect(asked(), before + 2);
      expect(find.byType(ErrorView), findsNothing);
      expect(find.text('Play'), findsOneWidget);
    }, variant: _desktop);

    testWidgets('a failed search: F5 tries again while typing, Ctrl+R types', (
      tester,
    ) async {
      // Titles and people, the two halves of a search.
      final api = fixtureApi([
        FakeApiClient.path('video/V/2/', (ApiRequest _) => offline),
        FakeApiClient.path('AdvancedSearch', (ApiRequest _) => offline),
      ]);
      int asked() =>
          api.requests.where((r) => r.path.contains('video/V/2/')).length;
      await _app(tester, api: api);
      await _ctrl(tester, LogicalKeyboardKey.keyF);
      await tester.enterText(find.byType(TextField), 'tenet');
      await tester.pump(searchDebounce);
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsOneWidget);
      expect(_inSearchField(), isTrue);
      final before = asked();
      expect(await _ctrl(tester, LogicalKeyboardKey.keyR), isFalse);
      expect(asked(), before);
      expect(await _key(tester, LogicalKeyboardKey.f5), isTrue);
      expect(asked(), greaterThan(before));
      expect(_inSearchField(), isTrue);
    }, variant: _desktop);

    testWidgets('macOS: ⌘[ goes back, ⌘, opens Settings, ⌘← edits text while '
        'typing, and ⌘ shortcuts work on an Arabic layout', (tester) async {
      await _app(tester);
      await _push(tester, '/home/title/3119279');
      await _push(tester, '/home/title/4328');

      // ⌘[ goes back.
      expect(await _ctrl(tester, LogicalKeyboardKey.bracketLeft), isTrue);
      expect(_location(tester), '/home/title/3119279');

      // ⌘, opens Settings, and pressing it again returns to Settings' root.
      expect(await _ctrl(tester, LogicalKeyboardKey.comma), isTrue);
      expect(_location(tester), '/settings');
      await _push(tester, '/settings/log');
      expect(_location(tester), '/settings/log');
      expect(await _ctrl(tester, LogicalKeyboardKey.comma), isTrue);
      expect(_location(tester), '/settings');

      // While typing in the search field, ⌘← moves the caret to the start of
      // the text instead of navigating back.
      await _ctrl(tester, LogicalKeyboardKey.keyF);
      await tester.enterText(find.byType(TextField), 'tenet');
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.selection.baseOffset, 5);
      await _altLeft(tester);
      expect(_location(tester), '/search');
      expect(_inSearchField(), isTrue);
      expect(field.controller!.selection.baseOffset, 0);

      // Non-Latin (Arabic) layout with ⌘ held falls back to the physical key.
      Future<void> pressMetaArabic(
        PhysicalKeyboardKey physical,
        int codePoint,
      ) async {
        final logical = LogicalKeyboardKey(codePoint);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        final down = KeyDownEvent(
          physicalKey: physical,
          logicalKey: logical,
          character: String.fromCharCode(codePoint),
          timeStamp: Duration.zero,
        );
        final up = KeyUpEvent(
          physicalKey: physical,
          logicalKey: logical,
          timeStamp: const Duration(milliseconds: 10),
        );
        HardwareKeyboard.instance.handleKeyEvent(down);
        // ignore: deprecated_member_use
        ServicesBinding.instance.keyEventManager.keyMessageHandler?.call(
          // ignore: deprecated_member_use
          KeyMessage([down], null),
        );
        HardwareKeyboard.instance.handleKeyEvent(up);
        // ignore: deprecated_member_use
        ServicesBinding.instance.keyEventManager.keyMessageHandler?.call(
          // ignore: deprecated_member_use
          KeyMessage([up], null),
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
      }

      // ⌘+١ (digit1) -> Home (its saved page, then its first page).
      await pressMetaArabic(PhysicalKeyboardKey.digit1, 0x0661);
      expect(_location(tester), '/home/title/3119279');
      await pressMetaArabic(PhysicalKeyboardKey.digit1, 0x0661);
      expect(_location(tester), '/home');
      // ⌘+ب (keyF) -> Search.
      await pressMetaArabic(PhysicalKeyboardKey.keyF, 0x0628);
      expect(_location(tester), '/search');
      expect(_inSearchField(), isTrue);
      // ⌘+و (comma) -> Settings.
      await pressMetaArabic(PhysicalKeyboardKey.comma, 0x0648);
      expect(_location(tester), '/settings');
      // ⌘+ج (bracketLeft) -> Back.
      await _push(tester, '/settings/log');
      await pressMetaArabic(PhysicalKeyboardKey.bracketLeft, 0x062C);
      expect(_location(tester), '/settings');
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('phones have none of them', (tester) async {
      await _app(tester);
      await _push(tester, '/home/title/3119279');
      await _ctrl(tester, LogicalKeyboardKey.keyF);
      await _slash(tester);
      expect(_location(tester), '/home/title/3119279');
      await _ctrl(tester, LogicalKeyboardKey.digit3);
      expect(_location(tester), '/home/title/3119279');
    });
  });

  group('Tab', () {
    for (final language in ['en', 'ar']) {
      testWidgets('starts at the bar, then the page from the top '
          '($language)', (tester) async {
        await _app(tester, language: language);
        // The bar's tabs, its search field (passed through, not opened),
        // then Settings.
        final bar = <String>[];
        for (var i = 0; i < 5; i++) {
          await _key(tester, LogicalKeyboardKey.tab);
          expect(_inBar(), isTrue, reason: 'stop $i');
          bar.add(_inSearchField() ? 'field' : _focusLabel().split(' ').first);
        }
        expect(
          bar,
          language == 'ar'
              ? ['الرئيسية', 'مكتبتي', 'التنزيلات', 'field', 'الإعدادات']
              : ['Home', 'Library', 'Downloads', 'field', 'Settings'],
        );
        expect(_location(tester), '/home', reason: 'Tab opened nothing');

        // The hero's banner, its Play and Favorite, the first row's "See
        // all", then its posters along the reading direction.
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_inBar(), isFalse);
        expect(_focused!.findAncestorWidgetOfExactType<PageView>(), isNotNull);
        final banner = _focusRect(tester);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_focusShows(language == 'ar' ? 'تشغيل' : 'Play'), isTrue);
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_focusRect(tester).top, greaterThan(banner.bottom));
        final posters = <Rect>[];
        for (var i = 0; i < 4; i++) {
          await _key(tester, LogicalKeyboardKey.tab);
          expect(
            _focused!.findAncestorWidgetOfExactType<PosterCard>(),
            isNotNull,
          );
          posters.add(_focusRect(tester));
        }
        for (var i = 1; i < posters.length; i++) {
          expect(posters[i].top, posters[0].top);
          if (language == 'ar') {
            expect(posters[i].left, lessThan(posters[i - 1].left));
          } else {
            expect(posters[i].left, greaterThan(posters[i - 1].left));
          }
        }

        // Back past the start of the page: the bar's last stop.
        for (var i = 0; i < 8; i++) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pumpAndSettle();
        }
        expect(_inBar(), isTrue);
        expect(
          _focusLabel(),
          startsWith(language == 'ar' ? 'الإعدادات' : 'Settings'),
        );
      }, variant: _desktop);
    }

    // A long download folder (Windows': C:\Users\<name>\Videos\Cinemakom)
    // wraps in the test font; in a short window Settings scrolls.
    for (final (folder, height) in [
      (null, 800.0),
      (r'C:\Users\SomeLongerName\Videos\Cinemakom', 800.0),
      (null, 600.0),
    ]) {
      testWidgets('a page top to bottom, every stop in sight (Settings'
          '${folder == null ? '' : ', a long download folder'}'
          '${height == 800 ? '' : ', ${height.round()} tall'})', (
        tester,
      ) async {
        await _app(tester, downloadFolder: folder, height: height);
        await _ctrl(tester, LogicalKeyboardKey.digit5);
        for (var i = 0; i < 5; i++) {
          await _key(tester, LogicalKeyboardKey.tab);
        }
        var last = -1.0;
        var rows = 0;
        while (true) {
          await _key(tester, LogicalKeyboardKey.tab);
          if (_inBar()) break;
          final r = _focusRect(tester);
          // Down the page, not the screen: once the page scrolls, each new
          // stop is brought in at the bottom, where the last one was. (A
          // Windows download folder, longer, wraps in the test font and
          // makes Settings scroll.)
          final page = Scrollable.maybeOf(_focused!);
          final pageTop = page == null
              ? 0.0
              : (page.context.findRenderObject()! as RenderBox)
                    .localToGlobal(Offset.zero)
                    .dy;
          final top = r.top - pageTop + (page?.position.pixels ?? 0);
          expect(top, greaterThan(last), reason: _focusLabel());
          expect(r.top, greaterThanOrEqualTo(0));
          expect(r.bottom, lessThanOrEqualTo(height));
          last = top;
          if (_focused!.findAncestorWidgetOfExactType<SettingsRow>() != null) {
            rows++;
          }
          expect(rows, lessThan(30), reason: 'it comes round to the bar');
        }
        expect(rows, greaterThanOrEqualTo(8));
      }, variant: _desktop);
    }

    testWidgets('never stops in a hidden tab or on a row\'s arrows', (
      tester,
    ) async {
      await _app(tester);
      // Search built, then hidden.
      await _ctrl(tester, LogicalKeyboardKey.digit2);
      await _ctrl(tester, LogicalKeyboardKey.digit1);
      for (var i = 0; i < 60; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
        expect(_focused!.findAncestorWidgetOfExactType<SearchScreen>(), isNull);
        expect(_focused!.widget, isNot(isA<IconButton>()));
        expect(
          _focused!.findAncestorWidgetOfExactType<IconButton>()?.icon,
          isNot(
            anyOf(
              isA<Icon>().having((i) => i.icon, 'icon', Icons.chevron_left),
              isA<Icon>().having((i) => i.icon, 'icon', Icons.chevron_right),
            ),
          ),
        );
      }
    }, variant: _desktop);

    testWidgets('switching tabs from the page leaves no ring on the bar '
        '(found on the laptop)', (tester) async {
      await _app(tester);
      // Through the bar into the page, so the bar's tabs were focused.
      for (var i = 0; i < 6; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
      }
      expect(_inBar(), isFalse);
      await _ctrl(tester, LogicalKeyboardKey.keyF);
      await _key(tester, LogicalKeyboardKey.escape);
      await _ctrl(tester, LogicalKeyboardKey.digit1);
      expect(_inBar(), isFalse, reason: 'the focus fell on a bar tab');
      await _ctrl(tester, LogicalKeyboardKey.digit3);
      await _ctrl(tester, LogicalKeyboardKey.digit1);
      expect(_inBar(), isFalse);
      // Nothing in particular has it: Tab starts at the bar.
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_focusLabel(), startsWith('Home'));

      // The same with clicks on the bar, from a poster with the focus.
      for (var i = 0; i < 5; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
      }
      expect(_inBar(), isFalse);
      for (final tab in ['Library', 'Home']) {
        await tester.tap(findTab(tab), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(_inBar(), isFalse, reason: 'after a click on $tab');
      }
    }, variant: _desktop);

    testWidgets('a dialog opened with Enter gives the focus back to its row '
        'when Esc closes it', (tester) async {
      await _app(tester);
      await _ctrl(tester, LogicalKeyboardKey.digit5);
      for (var i = 0; i < 6; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
      }
      expect(_focusShows('Language'), isTrue);
      await _key(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(Dialog), findsNothing);
      expect(_focusShows('Language'), isTrue);
      // And Tab goes on from there.
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_focusShows('Theme'), isTrue);
    }, variant: _desktop);

    testWidgets('the arrow keys move along a row and between rows', (
      tester,
    ) async {
      await _app(tester);
      for (var i = 0; i < 10; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
      }
      String? poster() =>
          _focused!.findAncestorWidgetOfExactType<PosterCard>()?.item.id;
      final first = poster();
      final start = _focusRect(tester);
      expect(first, isNotNull);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      final right = _focusRect(tester);
      expect(right.left, greaterThan(start.left));
      expect(right.top, start.top);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      final down = _focusRect(tester);
      expect(poster(), isNotNull, reason: 'a poster in the next row');
      expect(down.left, right.left, reason: 'the same column');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(poster(), first);
    }, variant: _desktop);

    testWidgets('Enter opens what has the focus; back brings the focus back '
        'to it', (tester) async {
      await _app(tester);
      // The bar's five stops, the banner, Play, Favorite, "See all", and
      // the first poster.
      for (var i = 0; i < 10; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
      }
      final poster = _focused!.findAncestorWidgetOfExactType<PosterCard>();
      expect(poster, isNotNull);
      await _key(tester, LogicalKeyboardKey.enter);
      expect(find.byType(DetailsScreen), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(DetailsScreen), findsNothing);
      expect(
        _focused!.findAncestorWidgetOfExactType<PosterCard>()?.item.id,
        poster!.item.id,
      );
    }, variant: _desktop);
  });

  group('the focus ring', () {
    bool ringOn(WidgetTester tester, String tab) {
      final box = tester.widget<Container>(
        find
            .descendant(of: findTab(tab), matching: find.byType(Container))
            .first,
      );
      final side =
          ((box.foregroundDecoration! as ShapeDecoration).shape
                  as RoundedSuperellipseBorder)
              .side;
      return side.color == MarqueeColors.bulb;
    }

    testWidgets('shows for the keyboard, hides after a click, and comes '
        'back with the next key', (tester) async {
      await _app(tester);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(ringOn(tester, 'Home'), isTrue);
      expect(
        FocusManager.instance.highlightMode,
        FocusHighlightMode.traditional,
      );

      // A click on the page (not on anything): the ring goes, the focus
      // stays where it was.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1270, 790));
      addTearDown(mouse.removePointer);
      await mouse.down(const Offset(1270, 790));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
      expect(ringOn(tester, 'Home'), isFalse);
      expect(_inBar(), isTrue);

      await _key(tester, LogicalKeyboardKey.tab);
      expect(ringOn(tester, 'Library'), isTrue);
    }, variant: _desktop);

    testWidgets('a click never shows one', (tester) async {
      await _app(tester);
      await tester.tap(find.text('Library'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
      expect(ringOn(tester, 'Library'), isFalse);
    }, variant: _desktop);
  });
}
