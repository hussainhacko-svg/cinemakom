// The hero's mouse behaviour (docs/DESKTOP.md §4, K2). The top bar's
// states are in test/app/shell/top_bar_test.dart.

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

double _heroPage(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView).first).controller!.page!;

void main() {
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
    // Past half the page (710 dp at 1280 wide): it turns.
    for (var i = 0; i < 14; i++) {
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
