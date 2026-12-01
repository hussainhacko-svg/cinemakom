// The player's controls hover and press like the app's buttons on desktop
// (DESIGN.md §5, docs/DESKTOP.md K5): bare buttons over the video, chips,
// the bulb Play. Phones keep their own looks.

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:cinemakom/features/player/widgets/controls_overlay.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/fake_engine.dart';
import '../helpers/app_harness.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

Future<FakeEngine> _player(WidgetTester tester) async {
  final engine = FakeEngine();
  await pumpApp(
    tester,
    engine: engine,
    width: 1280,
    height: 800,
    devicePixelRatio: 1,
  );
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push('/home/title/3119279');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Play'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  engine.emitReady();
  await tester.pump();
  expect(find.byType(PlayerScreen), findsOneWidget);
  return engine;
}

/// The Material a button paints its fill and border with.
Material _material(WidgetTester tester, Finder button) =>
    tester.widget<Material>(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );

BorderSide? _side(Material m) => switch (m.shape) {
  final OutlinedBorder b => b.side,
  _ => null,
};

Finder _button(Finder inside) => find
    .ancestor(
      of: inside,
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    )
    .first;

/// Hovers, then holds down, the button [inside], and gives its fill and
/// border in each state.
Future<List<(Color?, BorderSide?)>> _states(
  WidgetTester tester,
  Finder inside,
) async {
  final button = _button(inside);
  (Color?, BorderSide?) now() {
    final m = _material(tester, button);
    return (m.color, _side(m));
  }

  final normal = now();
  // No Material wash over the fill (the button's own style would win over
  // the theme's none).
  final own = tester.widget<ButtonStyleButton>(button).style?.overlayColor;
  for (final states in [
    {WidgetState.hovered},
    {WidgetState.hovered, WidgetState.pressed},
  ]) {
    final wash = own?.resolve(states);
    expect(wash == null || wash.a == 0, isTrue, reason: 'overlay $wash');
  }
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(1, 1));
  await mouse.moveTo(tester.getCenter(button));
  await tester.pump(const Duration(milliseconds: 200));
  final hovered = now();
  expect(
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
    SystemMouseCursors.click,
  );
  await mouse.down(tester.getCenter(button));
  await tester.pump(const Duration(milliseconds: 200));
  final pressed = now();
  // Off the button before letting go, so nothing is pressed for real.
  await mouse.moveTo(const Offset(1, 1));
  await mouse.up();
  await mouse.removePointer();
  await tester.pump(const Duration(milliseconds: 200));
  return [normal, hovered, pressed];
}

void main() {
  testWidgets('bare buttons over the video: an icon button\'s looks', (
    tester,
  ) async {
    await _player(tester);
    final back = find.descendant(
      of: find.byType(ControlsOverlay),
      matching: find.byTooltip('Back'),
    );
    final [normal, hovered, pressed] = await _states(tester, back);
    expect(normal.$1, Colors.transparent);
    expect(hovered.$1, MarqueeColors.boothRaised);
    expect(pressed.$1, MarqueeColors.velvet);
  }, variant: _desktop);

  testWidgets('Play: the primary button\'s looks', (tester) async {
    await _player(tester);
    final [normal, hovered, pressed] = await _states(
      tester,
      find.byTooltip('Pause'),
    );
    expect(normal.$1, MarqueeColors.bulb);
    expect(hovered.$1, MarqueeColors.bulbBright);
    expect(pressed.$1, MarqueeColors.bulbDeep);
  }, variant: _desktop);

  testWidgets('the top bar\'s chips: a chip\'s looks', (tester) async {
    await _player(tester);
    final [normal, hovered, pressed] = await _states(
      tester,
      find.text('1080p'),
    );
    expect(normal.$1, MarqueeColors.booth);
    expect(normal.$2?.color, MarqueeColors.velvet);
    expect(hovered.$1, MarqueeColors.booth);
    expect(hovered.$2?.color, MarqueeColors.cream);
    expect(pressed.$1, MarqueeColors.boothRaised);
  }, variant: _desktop);

  group('each look', () {
    const base = ButtonStyle();
    Color? fill(PlayerButtonLook look, Set<WidgetState> states) =>
        playerButtonStyle(
          base,
          look,
          desktop: true,
        ).backgroundColor?.resolve(states);
    BorderSide? side(PlayerButtonLook look, Set<WidgetState> states) =>
        playerButtonStyle(base, look, desktop: true).side?.resolve(states);
    const hovered = {WidgetState.hovered};
    const pressed = {WidgetState.hovered, WidgetState.pressed};
    const focused = {WidgetState.focused};

    test('hover and press fills (DESIGN.md §5)', () {
      expect(fill(PlayerButtonLook.bare, hovered), MarqueeColors.boothRaised);
      expect(fill(PlayerButtonLook.bare, pressed), MarqueeColors.velvet);
      expect(fill(PlayerButtonLook.chip, pressed), MarqueeColors.boothRaised);
      expect(fill(PlayerButtonLook.raised, {}), MarqueeColors.boothRaised);
      expect(fill(PlayerButtonLook.raised, pressed), MarqueeColors.velvet);
      expect(
        fill(PlayerButtonLook.outlined, hovered),
        MarqueeColors.boothRaised,
      );
      expect(fill(PlayerButtonLook.primary, hovered), MarqueeColors.bulbBright);
      expect(fill(PlayerButtonLook.primary, pressed), MarqueeColors.bulbDeep);
    });

    test('the keyboard ring: bulb, cream around the bulb Play', () {
      for (final look in [
        PlayerButtonLook.bare,
        PlayerButtonLook.chip,
        PlayerButtonLook.raised,
        PlayerButtonLook.outlined,
      ]) {
        final ring = side(look, focused)!;
        expect(ring.color, MarqueeColors.bulb, reason: '$look');
        expect(ring.width, 2);
        expect(ring.strokeAlign, BorderSide.strokeAlignOutside);
        // Hover never looks like focus.
        expect(side(look, hovered)?.color, isNot(MarqueeColors.bulb));
      }
      expect(
        side(PlayerButtonLook.primary, focused)!.color,
        MarqueeColors.cream,
      );
    });

    test('the hand, and no Material wash', () {
      for (final look in PlayerButtonLook.values) {
        final s = playerButtonStyle(
          IconButton.styleFrom(foregroundColor: MarqueeColors.cream),
          look,
          desktop: true,
        );
        if (look == PlayerButtonLook.link) {
          // The theme's text button does it all.
          expect(s.overlayColor, isNull);
          expect(s.foregroundColor, isNull);
          continue;
        }
        expect(
          s.mouseCursor?.resolve({}),
          SystemMouseCursors.click,
          reason: '$look',
        );
        expect(s.overlayColor?.resolve(hovered), Colors.transparent);
      }
    });

    test('phones keep their style, with the focus ring', () {
      final phone = IconButton.styleFrom(
        backgroundColor: MarqueeColors.bulb,
        hoverColor: MarqueeColors.bulbBright,
      );
      for (final look in PlayerButtonLook.values) {
        final s = playerButtonStyle(phone, look, desktop: false);
        expect(s.backgroundColor, phone.backgroundColor, reason: '$look');
        expect(s.overlayColor, phone.overlayColor);
        expect(s.side?.resolve(focused)?.color, MarqueeColors.bulb);
      }
    });
  });
}
