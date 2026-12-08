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
  Duration timeStamp = Duration.zero,
}) => tester.sendEventToBinding(
  PointerScrollEvent(
    timeStamp: timeStamp,
    position: at,
    scrollDelta: Offset(dx, dy),
    kind: kind,
  ),
);

/// Notches [gap] apart (frames of 16 ms between them), and how far the
/// page moved in each frame until it stops.
Future<List<double>> _spin(
  WidgetTester tester,
  ScrollPosition page, {
  required int notches,
  required Duration gap,
}) async {
  const frame = Duration(microseconds: 16667);
  final moved = <double>[];
  var shown = page.pixels;
  var clock = Duration.zero;
  var next = Duration.zero;
  var sent = 0;
  await tester.pump();
  for (var i = 0; i < 200; i++) {
    if (sent < notches && clock >= next) {
      await _notch(tester, const Offset(400, 500), timeStamp: clock);
      sent++;
      next += gap;
    }
    await tester.pump(frame);
    clock += frame;
    moved.add(page.pixels - shown);
    shown = page.pixels;
    if (sent == notches && !page.activity!.isScrolling) break;
  }
  // From the first frame that moved to the last.
  final first = moved.indexWhere((d) => d != 0);
  final last = moved.lastIndexWhere((d) => d != 0);
  return moved.sublist(first, last + 1);
}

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

  testWidgets('every frame moves while the wheel turns, at the speed it '
      'had: no stall or lurch at a notch', (tester) async {
    for (final gap in const [40, 120]) {
      await _pumpPage(tester);
      final page = _position(tester, _page);
      page.jumpTo(0);
      final moved = await _spin(
        tester,
        page,
        notches: 6,
        gap: Duration(milliseconds: gap),
      );
      expect(moved, everyElement(greaterThan(0)), reason: '$gap ms: $moved');
      expect(page.pixels, 600, reason: 'nothing lost');
      // The speed changes gradually: never doubles or halves from one
      // frame to the next while notches keep coming.
      final steady = moved.sublist(1, moved.length - 4);
      for (var i = 1; i < steady.length; i++) {
        expect(
          steady[i] / steady[i - 1],
          inInclusiveRange(0.5, 2.0),
          reason: '$gap ms, frame $i: $moved',
        );
      }
    }
  });

  testWidgets('strokes of quick notches (a finger turning the wheel, '
      'lifting, turning again) flow into one motion', (tester) async {
    await _pumpPage(tester);
    final page = _position(tester, _page);
    page.jumpTo(0);
    // Four strokes of 4 notches 18 ms apart, 140 ms between strokes.
    final notches = [
      for (var s = 0; s < 4; s++)
        for (var n = 0; n < 4; n++) Duration(milliseconds: s * 194 + n * 18),
    ];
    const frame = Duration(microseconds: 16667);
    final moved = <double>[];
    var clock = Duration.zero;
    var shown = 0.0;
    var next = 0;
    await tester.pump();
    while (next < notches.length) {
      while (next < notches.length && notches[next] <= clock) {
        await _notch(
          tester,
          const Offset(400, 500),
          dy: 50,
          timeStamp: notches[next++],
        );
      }
      await tester.pump(frame);
      clock += frame;
      moved.add(page.pixels - shown);
      shown = page.pixels;
    }
    // Every frame from the first notch to the last moves (with the old
    // 50 ms glides a third stood still between strokes).
    expect(moved, everyElement(greaterThan(0.5)), reason: '$moved');
    await tester.pumpAndSettle();
    expect(page.pixels, 800, reason: 'nothing lost');
  });

  testWidgets('after quick notches it settles sooner than after slow '
      'ones (snappy, and slow ones are easy to follow)', (tester) async {
    // Frames from the last notch until it stops.
    Future<int> tail(int gapMs) async {
      await _pumpPage(tester);
      final page = _position(tester, _page);
      page.jumpTo(0);
      final moved = await _spin(
        tester,
        page,
        notches: 4,
        gap: Duration(milliseconds: gapMs),
      );
      return moved.length - (3 * gapMs / 16.667).ceil();
    }

    // Quick ones get the shortest, 150 ms (9 frames); slow ones twice
    // their gap, up to the longest, 200 ms (12 frames).
    final quick = await tail(40);
    final slow = await tail(120);
    expect(quick, inInclusiveRange(8, 10));
    expect(slow, inInclusiveRange(11, 13));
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
