// The hover, press and keyboard-focus looks (docs/DESKTOP.md §4) and the
// click cursor, on desktop; phones keep Material's ripple and no hover.

import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/theme/marquee_theme.dart';
import 'package:cinemakom/app/widgets/controls.dart';
import 'package:cinemakom/app/widgets/media_image.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/app/widgets/pressable.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/core/network/api_endpoints.dart' show VideoKind;
import 'package:cinemakom/features/settings/widgets/settings_group.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _item = MediaItem(
  id: '1',
  title: LocalizedText(en: 'Tenet'),
  kind: VideoKind.movies,
  year: 2020,
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [networkImagesProvider.overrideWithValue(false)],
      child: MaterialApp(
        theme: buildMarqueeTheme(arabic: false),
        home: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  return g;
}

MouseCursor? _cursor() =>
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

/// The Material a button paints its fill and border with.
Material _buttonMaterial(WidgetTester tester, Finder button) =>
    tester.widget<Material>(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );

BorderSide? _side(Material m) => switch (m.shape) {
  final OutlinedBorder b => b.side,
  _ => null,
};

/// A test on Linux and on Windows (the variant resets the platform after it).
void _desktopTest(String name, WidgetTesterCallback body) => testWidgets(
  name,
  body,
  variant: TargetPlatformVariant({
    TargetPlatform.linux,
    TargetPlatform.windows,
  }),
);

void main() {
  group('desktop', () {
    _desktopTest('no ripple', (tester) async {
      final theme = buildMarqueeTheme(arabic: false);
      expect(theme.splashFactory, NoSplash.splashFactory);
    });

    _desktopTest('Pressable: hover, press, keyboard focus and the cursor', (
      tester,
    ) async {
      late PressStates seen;
      var taps = 0;
      await _pump(
        tester,
        Pressable(
          onTap: () => taps++,
          builder: (context, s) {
            seen = s;
            return const SizedBox(width: 100, height: 100);
          },
        ),
      );
      final center = tester.getCenter(find.byType(Pressable));
      expect(seen, (hovered: false, pressed: false, focused: false));

      final mouse = await _mouse(tester);
      await mouse.moveTo(center);
      await tester.pump();
      expect(seen.hovered, isTrue);
      expect(_cursor(), SystemMouseCursors.click);

      await mouse.down(center);
      await tester.pump();
      expect(seen.pressed, isTrue);
      await mouse.up();
      await tester.pump();
      expect(seen.pressed, isFalse);
      expect(taps, 1);
      // A click never shows the keyboard's ring.
      expect(seen.focused, isFalse);

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(seen.hovered, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(seen.focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(taps, 2);
    });

    _desktopTest('hovering a poster in a row of 20 rebuilds only that card '
        '(rule 4)', (tester) async {
      await _pump(
        tester,
        SizedBox(
          height: PosterCard.heightFor(120),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < 20; i++)
                SizedBox(
                  width: 120,
                  child: PosterCard(item: _item, onTap: () {}),
                ),
            ],
          ),
        ),
      );
      final third = find.byType(PosterCard).at(2);
      final size = tester.getSize(third);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(find.byType(PosterCard).first));
      await tester.pumpAndSettle();

      final rebuilt = <Element>[];
      debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await mouse.moveTo(tester.getCenter(third));
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = null;

      // The card it left and the card it entered, nothing else.
      expect(rebuilt.where((e) => e.widget is Pressable).length, 2);
      expect(rebuilt.where((e) => e.widget is PosterCard), isEmpty);
      expect(rebuilt.where((e) => e.widget is ListView), isEmpty);
      expect(tester.getSize(third), size);
    });

    _desktopTest('Pressable without onTap keeps the arrow', (tester) async {
      await _pump(
        tester,
        Pressable(
          onTap: null,
          builder: (context, s) => const SizedBox(width: 100, height: 100),
        ),
      );
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(find.byType(Pressable)));
      await tester.pump();
      expect(_cursor(), SystemMouseCursors.basic);
    });

    _desktopTest('poster: velvetStrong ring and bulb title on hover, dust '
        'while pressed, bulb ring for the keyboard', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 150,
          child: PosterCard(item: _item, onTap: () {}),
        ),
      );
      Color? ring() {
        final box = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(PosterCard),
            matching: find.byType(AnimatedContainer),
          ),
        );
        final border =
            (box.foregroundDecoration! as BoxDecoration).border! as Border;
        return border.top.color.a == 0 ? null : border.top.color;
      }

      Color? title() => tester
          .widget<AnimatedDefaultTextStyle>(
            find.descendant(
              of: find.byType(PosterCard),
              matching: find.byType(AnimatedDefaultTextStyle),
            ),
          )
          .style
          .color;

      expect(ring(), isNull);
      expect(title(), isNot(MarqueeColors.bulb));

      final mouse = await _mouse(tester);
      final center = tester.getCenter(find.byType(PosterCard));
      await mouse.moveTo(center);
      await tester.pumpAndSettle();
      expect(ring(), MarqueeColors.velvetStrong);
      expect(title(), MarqueeColors.bulb);
      expect(_cursor(), SystemMouseCursors.click);

      await mouse.down(center);
      await tester.pump();
      expect(ring(), MarqueeColors.dust);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(ring(), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(ring(), MarqueeColors.bulb);
      // Focus alone isn't hover: the title stays as it is.
      expect(title(), isNot(MarqueeColors.bulb));
    });

    _desktopTest('settings row: boothRaised on hover, velvet pressed', (
      tester,
    ) async {
      await _pump(
        tester,
        SizedBox(
          width: 400,
          child: SettingsRow(label: 'Language', onTap: () {}),
        ),
      );
      Color fill() =>
          ((tester
                      .widget<AnimatedContainer>(find.byType(AnimatedContainer))
                      .decoration!
                  as BoxDecoration)
              .color)!;
      expect(fill().a, 0);
      final mouse = await _mouse(tester);
      final center = tester.getCenter(find.byType(SettingsRow));
      await mouse.moveTo(center);
      await tester.pumpAndSettle();
      expect(fill(), MarqueeColors.boothRaised);
      expect(_cursor(), SystemMouseCursors.click);
      await mouse.down(center);
      await tester.pump();
      expect(fill(), MarqueeColors.velvet);
      await mouse.up();
    });

    testWidgets(
      'settings rows round only the group\'s own corners (hover, press, '
      'ripple and ring)',
      (tester) async {
        await _pump(
          tester,
          SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SettingsGroup(
                  title: 'Playback',
                  rows: [
                    for (final label in ['First', 'Middle', 'Last'])
                      SettingsRow(label: label, onTap: () {}),
                  ],
                ),
                SettingsGroup(
                  title: 'General',
                  rows: [SettingsRow(label: 'Alone', onTap: () {})],
                ),
              ],
            ),
          ),
        );
        BorderRadius layer(String label) => tester
            .widget<StateLayer>(
              find.ancestor(
                of: find.text(label),
                matching: find.byType(StateLayer),
              ),
            )
            .borderRadius;
        BorderRadius? ink(String label) => tester
            .widget<InkWell>(
              find.ancestor(
                of: find.text(label),
                matching: find.byType(InkWell),
              ),
            )
            .borderRadius;
        const r = MarqueeRadius.card;
        const expected = {
          'First': BorderRadius.vertical(top: r),
          'Middle': BorderRadius.zero,
          'Last': BorderRadius.vertical(bottom: r),
          'Alone': BorderRadius.all(r),
        };
        for (final MapEntry(key: label, value: corners) in expected.entries) {
          expect(layer(label), corners, reason: label);
          expect(ink(label), corners, reason: label);
        }
      },
      variant: TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.android,
      }),
    );

    _desktopTest('chip: one border, cream hovered, bulb for the keyboard', (
      tester,
    ) async {
      await _pump(
        tester,
        FilterPill(label: 'Movies', selected: false, onTap: () {}),
      );
      final pill = find.byType(FilterPill);
      BorderSide side() => _side(_buttonMaterial(tester, pill))!;
      // The StateLayer draws no border of its own: a second outline over
      // the chip's made it look broken.
      BoxBorder? layerBorder() =>
          (tester
                      .widget<AnimatedContainer>(
                        find.descendant(
                          of: pill,
                          matching: find.byType(AnimatedContainer),
                        ),
                      )
                      .decoration!
                  as BoxDecoration)
              .border;

      expect(side().color, MarqueeColors.velvet);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(pill));
      await tester.pumpAndSettle();
      expect(side().color, MarqueeColors.cream);
      expect(side().width, 1);
      expect(layerBorder(), isNull);
      expect(_cursor(), SystemMouseCursors.click);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(side().color, MarqueeColors.velvet);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(side().color, MarqueeColors.bulb);
      expect(side().width, 2);
    });

    _desktopTest('filled button: bulbBright hovered, bulbDeep pressed, '
        'cream ring for the keyboard', (tester) async {
      await _pump(
        tester,
        FilledButton(onPressed: () {}, child: const Text('Play')),
      );
      final button = find.byType(FilledButton);
      expect(_buttonMaterial(tester, button).color, MarqueeColors.bulb);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(_buttonMaterial(tester, button).color, MarqueeColors.bulbBright);
      expect(_cursor(), SystemMouseCursors.click);
      await mouse.down(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(_buttonMaterial(tester, button).color, MarqueeColors.bulbDeep);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(
        _side(_buttonMaterial(tester, button))?.style,
        isNot(BorderStyle.solid),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final side = _side(_buttonMaterial(tester, button))!;
      expect(side.color, MarqueeColors.cream);
      expect(side.width, 2);
    });

    _desktopTest('outlined button: cream border and booth fill hovered', (
      tester,
    ) async {
      await _pump(
        tester,
        OutlinedButton(onPressed: () {}, child: const Text('Favorite')),
      );
      final button = find.byType(OutlinedButton);
      expect(
        _side(_buttonMaterial(tester, button))!.color,
        MarqueeColors.velvetStrong,
      );
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pumpAndSettle();
      final m = _buttonMaterial(tester, button);
      expect(_side(m)!.color, MarqueeColors.cream);
      expect(m.color, MarqueeColors.booth);
      expect(_cursor(), SystemMouseCursors.click);
      await mouse.down(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(_buttonMaterial(tester, button).color, MarqueeColors.boothRaised);
      await mouse.up();
    });

    _desktopTest('icon button with its own fill keeps the states', (
      tester,
    ) async {
      await _pump(
        tester,
        IconButton(
          onPressed: () {},
          style: marqueeIconButtonStyle(
            fill: MarqueeColors.booth,
            border: MarqueeColors.velvet,
          ),
          icon: const Icon(Icons.bookmark_border_rounded),
        ),
      );
      final button = find.byType(IconButton);
      expect(_buttonMaterial(tester, button).color, MarqueeColors.booth);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(_buttonMaterial(tester, button).color, MarqueeColors.boothRaised);
      expect(_cursor(), SystemMouseCursors.click);
      await mouse.down(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(_buttonMaterial(tester, button).color, MarqueeColors.velvet);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final side = _side(_buttonMaterial(tester, button))!;
      expect(side.color, MarqueeColors.bulb);
      expect(side.width, 2);
    });

    _desktopTest('text button: bulbBright and underlined hovered', (
      tester,
    ) async {
      await _pump(
        tester,
        TextButton(onPressed: () {}, child: const Text('See all')),
      );
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(find.byType(TextButton)));
      await tester.pumpAndSettle();
      final style = tester
          .widget<DefaultTextStyle>(
            find
                .ancestor(
                  of: find.text('See all'),
                  matching: find.byType(DefaultTextStyle),
                )
                .first,
          )
          .style;
      expect(style.color, MarqueeColors.bulbBright);
      expect(style.decoration, TextDecoration.underline);
      expect(_cursor(), SystemMouseCursors.click);
    });
  });

  group('phone', () {
    testWidgets('keeps the ripple and draws no mouse states', (tester) async {
      final theme = buildMarqueeTheme(arabic: false);
      expect(theme.splashFactory, InkRipple.splashFactory);
      late PressStates seen;
      await _pump(
        tester,
        Pressable(
          onTap: () {},
          builder: (context, s) {
            seen = s;
            return const SizedBox(width: 100, height: 100);
          },
        ),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.byType(Pressable)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(seen.pressed, isFalse);
      await g.up();
    });

    testWidgets('a filled button keeps its flat bulb fill', (tester) async {
      await _pump(
        tester,
        FilledButton(onPressed: () {}, child: const Text('Play')),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.byType(FilledButton)),
      );
      await tester.pumpAndSettle();
      expect(
        _buttonMaterial(tester, find.byType(FilledButton)).color,
        MarqueeColors.bulb,
      );
      await g.up();
    });
  });
}
