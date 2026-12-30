// The floating tab bar's liquid glass (DESIGN.md §5; owner, 2026-12-10:
// phones only): where it is glass and where it stays solid, and a device
// whose frames it made late keeping it solid.
//
// flutter_tester draws with Skia, which can't run the shader over the
// backdrop: these tests check the choice and the bar's colours, not the
// glass's look (that is checked on a phone, integration_test/
// glass_perf_test.dart for its cost).

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/shell/floating_tab_bar.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/widgets/liquid_glass.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/platform/platform_info.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/features/settings/widgets/settings_group.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

final _glass = find.descendant(
  of: find.byType(FloatingTabBar),
  matching: find.byType(LiquidGlass),
);

/// The capsule: the bar's own Material.
final _capsule = find
    .descendant(
      of: find.byType(FloatingTabBar),
      matching: find.byType(Material),
    )
    .first;

Color? _pillColour(WidgetTester tester) =>
    (tester
                .widget<DecoratedBox>(find.byKey(const ValueKey('tab-pill')))
                .decoration
            as ShapeDecoration)
        .color;

void _expectSolid(WidgetTester tester) {
  expect(_glass, findsNothing);
  expect(tester.widget<Material>(_capsule).color, MarqueeColors.booth);
  expect(_pillColour(tester), MarqueeColors.bulbGlow);
}

void main() {
  tearDown(() {
    LiquidGlassNotifier.debugBendsOverride = null;
    debugIsLowRamDeviceOverride = null;
  });

  testWidgets('off by default: solid even where it can run', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(tester);
    _expectSolid(tester);
  });

  testWidgets('turned on, on a phone that can bend the backdrop: glass', (
    tester,
  ) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(tester, store: _store(glass: 'on'));
    expect(_glass, findsOneWidget);
    final capsule = tester.widget<Material>(_capsule);
    expect(capsule.type, MaterialType.transparency);
    expect(_pillColour(tester), MarqueeColors.glassPill);
    // The glass is the capsule's size, under the whole bar.
    expect(tester.getRect(_glass), tester.getRect(_capsule));
    // Its edge is the glass's own: no outline, no drawn top light.
    expect((capsule.shape! as RoundedSuperellipseBorder).side, BorderSide.none);
    expect(
      tester
          .widget<CustomPaint>(find.byKey(const ValueKey('tab-top-light')))
          .foregroundPainter,
      isNull,
    );
  });

  testWidgets('the lens is under the pill, and glides with it', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(tester, store: _store(glass: 'on'));
    final pill = find.byKey(const ValueKey('tab-pill'));
    Rect lens() {
      final glass = tester.widget<LiquidGlass>(_glass);
      final origin = tester.getTopLeft(_glass);
      return glass.lens!.shift(origin);
    }

    expect(lens(), tester.getRect(pill));
    expect(tester.widget<LiquidGlass>(_glass).lensRadius, 24);
    await tester.tap(findTab('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(lens(), tester.getRect(pill));
    expect(
      lens().center.dx,
      lessThan(tester.getCenter(findTab('Settings')).dx),
    );
    await tester.pumpAndSettle();
    expect(lens(), tester.getRect(pill));
    expect(lens().center.dx, tester.getCenter(findTab('Settings')).dx);
  });

  testWidgets('the lens is under the pill in Arabic too (right to left)', (
    tester,
  ) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(
      tester,
      store: _store(language: 'ar', glass: 'on'),
    );
    final glass = tester.widget<LiquidGlass>(_glass);
    expect(
      glass.lens!.shift(tester.getTopLeft(_glass)),
      tester.getRect(find.byKey(const ValueKey('tab-pill'))),
    );
  });

  testWidgets('a renderer that can\'t (Skia): solid', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = false;
    await pumpApp(tester, store: _store(glass: 'on'));
    _expectSolid(tester);
  });

  testWidgets('a low-RAM phone: solid', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    debugIsLowRamDeviceOverride = true;
    await pumpApp(tester, store: _store(glass: 'on'));
    _expectSolid(tester);
  });

  testWidgets('a narrow desktop window: solid', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(tester, store: _store(glass: 'on'));
    _expectSolid(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a phone where it made frames late stays solid', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(tester, store: _store(glass: 'slow'));
    _expectSolid(tester);
  });

  testWidgets('turned off in Settings, it stays solid', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    await pumpApp(tester, store: _store(glass: 'off'));
    _expectSolid(tester);
  });

  testWidgets('too slow: solid at once, saved and logged', (tester) async {
    LiquidGlassNotifier.debugBendsOverride = true;
    final store = _store(glass: 'on');
    await pumpApp(tester, store: store);
    expect(_glass, findsOneWidget);
    _notifier(tester).tooSlow('median raster 12.0 ms');
    await tester.pumpAndSettle();
    _expectSolid(tester);
    expect(store.getString(PreferenceKeys.liquidGlass), 'slow');
    expect(_glassLog(), ['liquid glass off, too slow: median raster 12.0 ms']);
  });

  group('Settings → General → Liquid glass', () {
    testWidgets('off by default; a tap turns it on and off, saved', (
      tester,
    ) async {
      LiquidGlassNotifier.debugBendsOverride = true;
      final store = _store();
      await pumpApp(tester, store: store);
      await tapTab(tester, 'Settings');
      expect(_row('Off'), findsOneWidget);
      _expectSolid(tester);

      await tester.tap(find.text('Liquid glass'));
      await tester.pumpAndSettle();
      expect(_row('On'), findsOneWidget);
      expect(store.getString(PreferenceKeys.liquidGlass), 'on');
      expect(_glass, findsOneWidget);

      await tester.tap(find.text('Liquid glass'));
      await tester.pumpAndSettle();
      expect(_row('Off'), findsOneWidget);
      expect(store.getString(PreferenceKeys.liquidGlass), 'off');
      _expectSolid(tester);
      expect(_glassLog(), ['liquid glass on', 'liquid glass off']);
    });

    testWidgets('turned off for being slow: it says so, a tap tries again', (
      tester,
    ) async {
      LiquidGlassNotifier.debugBendsOverride = true;
      final store = _store(glass: 'slow');
      await pumpApp(tester, store: store);
      await tapTab(tester, 'Settings');
      expect(_row('Off, too slow here'), findsOneWidget);
      await tester.tap(find.text('Liquid glass'));
      await tester.pumpAndSettle();
      expect(_row('On'), findsOneWidget);
      expect(store.getString(PreferenceKeys.liquidGlass), 'on');
      expect(_glass, findsOneWidget);
    });

    testWidgets('in Arabic', (tester) async {
      LiquidGlassNotifier.debugBendsOverride = true;
      await pumpApp(tester, store: _store(language: 'ar'));
      await tapTab(tester, 'الإعدادات');
      final row = find.widgetWithText(SettingsRow, 'الزجاج السائل');
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('متوقف')),
        findsOneWidget,
      );
    });

    testWidgets('no row where it can\'t run', (tester) async {
      LiquidGlassNotifier.debugBendsOverride = false;
      await pumpApp(tester);
      await tapTab(tester, 'Settings');
      expect(find.text('Liquid glass'), findsNothing);
    });

    testWidgets('no row on a tablet: it has the top bar, not this one', (
      tester,
    ) async {
      LiquidGlassNotifier.debugBendsOverride = true;
      await pumpApp(tester, width: 900, height: 1200);
      await tapTab(tester, 'Settings');
      expect(find.text('Liquid glass'), findsNothing);
    });
  });
}

MemoryPreferenceStore _store({String language = 'en', String? glass}) =>
    MemoryPreferenceStore({
      PreferenceKeys.language: language,
      PreferenceKeys.liquidGlass: ?glass,
    });

LiquidGlassNotifier _notifier(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(liquidGlassProvider.notifier);

/// The Liquid glass row showing [value].
Finder _row(String value) => find.ancestor(
  of: find.text(value),
  matching: find.ancestor(
    of: find.text('Liquid glass'),
    matching: find.byType(SettingsRow),
  ),
);

List<String> _glassLog() => [
  for (final e in EventLog.instance.recent)
    if (e.tag == 'glass') e.message,
];
