// The mouse wheel glides (docs/DESKTOP.md §8.11): the motion changes,
// never what scrolls or how far.

import 'package:cinemakom/app/widgets/smooth_wheel.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _page = find.byKey(const ValueKey('page'));
final _row = find.byKey(const ValueKey('row'));

ScrollPosition _position(WidgetTester tester, Finder list) => tester
    .state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)).first,
    )
    .position;

Future<void> _pumpPage(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SmoothWheel(
        child: ListView(
          key: const ValueKey('page'),
          children: [
            SizedBox(
              height: 200,
              child: ListView(
                key: const ValueKey('row'),
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < 20; i++)
                    const SizedBox(width: 150, child: Placeholder()),
                ],
              ),
            ),
            for (var i = 0; i < 40; i++) const SizedBox(height: 100),
          ],
        ),
      ),
    ),
  );
}

Future<void> _notch(
  WidgetTester tester,
  Offset at, {
  double dy = 100,
  double dx = 0,
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) => tester.sendEventToBinding(
  PointerScrollEvent(position: at, scrollDelta: Offset(dx, dy), kind: kind),
);

void main() {
  testWidgets('a notch glides there instead of jumping', (tester) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    await _notch(tester, const Offset(400, 500));
    expect(page.pixels, 0, reason: 'no jump before the first frame');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final early = page.pixels;
    expect(early, inExclusiveRange(0, 100));
    await tester.pump(const Duration(milliseconds: 16));
    expect(page.pixels, inExclusiveRange(early, 100));
    expect(page.activity!.shouldIgnorePointer, isFalse, reason: 'hover');
    await tester.pumpAndSettle();
    expect(page.pixels, 100);
    expect(page.activity!.isScrolling, isFalse);
  });

  testWidgets('notches while it glides add up: nothing is lost', (
    tester,
  ) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    for (var i = 0; i < 3; i++) {
      await _notch(tester, const Offset(400, 500));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(page.pixels, lessThan(300));
    await tester.pumpAndSettle();
    expect(page.pixels, 300);
    // And back up.
    await _notch(tester, const Offset(400, 500), dy: -100);
    await _notch(tester, const Offset(400, 500), dy: -100);
    await tester.pumpAndSettle();
    expect(page.pixels, 100);
  });

  testWidgets('it stops at the ends', (tester) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    await _notch(tester, const Offset(400, 500), dy: -100);
    await tester.pumpAndSettle();
    expect(page.pixels, 0);
    for (var i = 0; i < 60; i++) {
      await _notch(tester, const Offset(400, 500));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await tester.pumpAndSettle();
    expect(page.pixels, page.maxScrollExtent);
  });

  testWidgets('over a row the page scrolls; with Shift the row does, and '
      'glides', (tester) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    final row = _position(tester, _row);
    await _notch(tester, const Offset(400, 100));
    await tester.pumpAndSettle();
    expect((page.pixels, row.pixels), (100.0, 0.0));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _notch(tester, tester.getCenter(_row));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(row.pixels, inExclusiveRange(0, 100));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect((page.pixels, row.pixels), (100.0, 100.0));
  });

  testWidgets('a touchpad keeps its own scrolling', (tester) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    await _notch(
      tester,
      const Offset(400, 500),
      kind: PointerDeviceKind.trackpad,
    );
    expect(page.pixels, 100);
  });

  testWidgets('a drag stops the glide where it is', (tester) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    await _notch(tester, const Offset(400, 500), dy: 400);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final gesture = await tester.startGesture(const Offset(400, 500));
    final held = page.pixels;
    await tester.pump(const Duration(milliseconds: 200));
    expect(page.pixels, held);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(page.pixels, lessThan(400));
  });

  testWidgets('other wheel listeners still get every notch', (tester) async {
    final seen = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SmoothWheel(
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) seen.add(e.scrollDelta.dy);
            },
            child: const ColoredBox(color: Color(0xFF000000)),
          ),
        ),
      ),
    );
    await _notch(tester, const Offset(400, 300));
    await _notch(tester, const Offset(400, 300), dy: -100);
    await tester.pumpAndSettle();
    expect(seen, [100, -100]);
  });
}
