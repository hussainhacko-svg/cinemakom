// The desktop rail's states and the hero's mouse behaviour
// (docs/DESKTOP.md §4, K2).

import 'package:cinemakom/app/shell/desktop_rail.dart';
import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/widgets/media_image.dart';
import 'package:cinemakom/features/details/details_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_harness.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

Future<TestGesture> _mouse(WidgetTester tester) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: const Offset(1279, 799));
  addTearDown(g.removePointer);
  return g;
}

Color? _railIcon(WidgetTester tester, IconData icon) => tester
    .widget<Icon>(
      find.descendant(
        of: find.byType(DesktopRail),
        matching: find.byIcon(icon),
      ),
    )
    .color;

Color _railPill(WidgetTester tester, IconData icon) {
  final box = tester.widget<AnimatedContainer>(
    find.ancestor(
      of: find.descendant(
        of: find.byType(DesktopRail),
        matching: find.byIcon(icon),
      ),
      matching: find.byType(AnimatedContainer),
    ),
  );
  return (box.decoration! as ShapeDecoration).color!;
}

double _heroPage(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView).first).controller!.page!;

void main() {
  testWidgets('desktop uses its own rail; hover lights a tab cream', (
    tester,
  ) async {
    await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
    expect(find.byType(DesktopRail), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // Home is selected: bulb on boothRaised. Search is dust, no pill.
    expect(_railIcon(tester, Icons.home_outlined), MarqueeColors.bulb);
    expect(_railPill(tester, Icons.home_outlined), MarqueeColors.boothRaised);
    expect(_railIcon(tester, Icons.search), MarqueeColors.dust);
    expect(_railPill(tester, Icons.search).a, 0);

    final mouse = await _mouse(tester);
    final search = tester.getCenter(
      find.descendant(
        of: find.byType(DesktopRail),
        matching: find.text('Search'),
      ),
    );
    await mouse.moveTo(search);
    await tester.pumpAndSettle();
    expect(_railIcon(tester, Icons.search), MarqueeColors.cream);
    expect(_railPill(tester, Icons.search), MarqueeColors.booth);

    await mouse.down(search);
    await tester.pumpAndSettle();
    expect(_railPill(tester, Icons.search), MarqueeColors.boothRaised);
    await mouse.up();
    await tester.pumpAndSettle();
    // The click went to Search.
    expect(_railIcon(tester, Icons.search), MarqueeColors.bulb);
    expect(find.byType(TextField), findsOneWidget);
  }, variant: _desktop);

  testWidgets('the compact rail (600–1200 dp) has labels under the icons', (
    tester,
  ) async {
    await pumpApp(tester, width: 900, height: 700, devicePixelRatio: 1);
    final rail = find.byType(DesktopRail);
    expect(rail, findsOneWidget);
    final icon = tester.getRect(
      find.descendant(of: rail, matching: find.byIcon(Icons.home_outlined)),
    );
    final label = tester.getRect(
      find.descendant(of: rail, matching: find.text('Home')),
    );
    expect(label.top, greaterThan(icon.bottom));
    expect(label.center.dx, moreOrLessEquals(icon.center.dx, epsilon: 1));
  }, variant: _desktop);

  testWidgets('tablets keep Material\'s rail', (tester) async {
    await pumpApp(tester, width: 900, height: 700, devicePixelRatio: 1);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(DesktopRail), findsNothing);
  });

  testWidgets('a mouse drag turns the hero\'s page and opens nothing; a '
      'click that wobbles a little opens the banner', (tester) async {
    await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
    final start = _heroPage(tester);
    final banner = tester.getCenter(
      find
          .descendant(
            of: find.byType(PageView).first,
            matching: find.byType(MediaImage),
          )
          .first,
    );
    final mouse = await _mouse(tester);
    await mouse.moveTo(banner);
    await mouse.down(banner);
    for (var i = 0; i < 12; i++) {
      await mouse.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await mouse.up();
    await tester.pumpAndSettle();
    expect(_heroPage(tester), start + 1);
    expect(find.byType(DetailsScreen), findsNothing);

    final at = tester.getCenter(
      find
          .descendant(
            of: find.byType(PageView).first,
            matching: find.byType(MediaImage),
          )
          .first,
    );
    await mouse.moveTo(at);
    await mouse.down(at);
    await mouse.moveBy(const Offset(-3, 1));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byType(DetailsScreen), findsOneWidget);
  }, variant: _desktop);

  testWidgets('the hero holds while the keyboard is on a banner', (
    tester,
  ) async {
    await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
    final start = _heroPage(tester);
    // Tab from the rail to the banner, as a keyboard user does.
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<PageView>(),
      isNotNull,
      reason: 'six Tabs reach the banner',
    );
    await tester.pump(const Duration(seconds: 25));
    await tester.pumpAndSettle();
    expect(_heroPage(tester), start);

    // Off the banner (to the bookmark beside Play): it turns again.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(_heroPage(tester), start + 1);
  }, variant: _desktop);

  testWidgets('the hero holds while the mouse is over it', (tester) async {
    await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
    final start = _heroPage(tester);

    final mouse = await _mouse(tester);
    await mouse.moveTo(
      tester.getCenter(
        find
            .descendant(
              of: find.byType(PageView).first,
              matching: find.byType(MediaImage),
            )
            .first,
      ),
    );
    await tester.pump(const Duration(seconds: 25));
    await tester.pumpAndSettle();
    expect(_heroPage(tester), start);

    await mouse.moveTo(const Offset(1279, 799));
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(_heroPage(tester), start + 1);
  }, variant: _desktop);
}
