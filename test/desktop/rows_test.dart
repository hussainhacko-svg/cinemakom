// Rows with a mouse (docs/DESKTOP.md §5.3, decision 3): the ‹ › arrows on
// hover, mouse drag past a slop, and the wheel left to the page.

import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/app/theme/marquee_theme.dart';
import 'package:cinemakom/app/widgets/pressable.dart';
import 'package:cinemakom/app/widgets/row_scroller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

/// 800 wide; the row is 150 tall at y 50, under a 2000-tall page.
const _rowTop = 50.0;
const _rowHeight = 150.0;

/// 30 items 100 wide, 10 apart, with a 20 dp gutter at each end: the 7
/// whole items in view are a page (7 × 100 + 6 × 10 = 760 = 800 − 2 × 20).
const _item = 100.0;
const _gap = 10.0;
const _pad = 20.0;
const _stride = _item + _gap;

class _Harness {
  final taps = <int>[];
  final page = ScrollController();
  ScrollController? row;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
  int count = 30,
  bool fixed = true,
  Color? backdrop,
  _Harness? harness,
}) async {
  final h = harness ?? _Harness();
  tester.view
    ..physicalSize = const Size(800, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMarqueeTheme(arabic: false),
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: ListView(
            controller: h.page,
            children: [
              const SizedBox(height: _rowTop),
              SizedBox(
                height: _rowHeight,
                child: DesktopRowScroller(
                  itemExtent: fixed ? _item : null,
                  spacing: _gap,
                  padding: _pad,
                  arrowCenter: 50,
                  backdrop: backdrop,
                  builder: (context, controller) {
                    h.row = controller;
                    return ListView.separated(
                      controller: controller,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: _pad,
                      ),
                      itemCount: count,
                      separatorBuilder: (_, _) => const SizedBox(width: _gap),
                      itemBuilder: (_, i) => SizedBox(
                        width: _item,
                        child: Pressable(
                          onTap: () => h.taps.add(i),
                          label: 'item $i',
                          builder: (_, _) => Text('item $i'),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    ),
  );
  return h;
}

Finder _arrow(IconData icon) => find.byIcon(icon);

/// Whether the arrow is showing and takes clicks.
bool _shown(WidgetTester tester, IconData icon) {
  final opacity = tester
      .widget<AnimatedOpacity>(
        find.ancestor(of: _arrow(icon), matching: find.byType(AnimatedOpacity)),
      )
      .opacity;
  final ignoring = tester
      .widgetList<IgnorePointer>(
        find.ancestor(of: _arrow(icon), matching: find.byType(IgnorePointer)),
      )
      .any((w) => w.ignoring);
  expect(opacity == 1, !ignoring, reason: 'shown and clickable together');
  return opacity == 1;
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  // Below the row, on the page.
  await g.addPointer(location: const Offset(400, 550));
  addTearDown(g.removePointer);
  return g;
}

Future<void> _click(WidgetTester tester, TestGesture mouse, Offset at) async {
  await mouse.moveTo(at);
  await tester.pump();
  await mouse.down(at);
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

const _inRow = Offset(400, _rowTop + 120);

/// A notch of a mouse wheel over the row.
Future<void> _wheel(WidgetTester tester, double dy) =>
    tester.sendEventToBinding(
      PointerScrollEvent(
        position: _inRow,
        scrollDelta: Offset(0, dy),
        kind: PointerDeviceKind.mouse,
        device: 1,
      ),
    );

MouseCursor? _cursor() =>
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

void main() {
  testWidgets('the arrows show only while the mouse is over the row', (
    tester,
  ) async {
    await _pump(tester);
    final mouse = await _mouse(tester);
    expect(_shown(tester, Icons.chevron_left), isFalse);
    expect(_shown(tester, Icons.chevron_right), isFalse);

    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    // At the start, only › (there's nothing before).
    expect(_shown(tester, Icons.chevron_left), isFalse);
    expect(_shown(tester, Icons.chevron_right), isTrue);

    await mouse.moveTo(const Offset(400, 550));
    await tester.pumpAndSettle();
    expect(_shown(tester, Icons.chevron_right), isFalse);
  }, variant: _desktop);

  testWidgets('› moves a page of whole items and lines the next one up with '
      'the gutter; ‹ comes back', (tester) async {
    final h = await _pump(tester);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();

    final forward = tester.getCenter(_arrow(Icons.chevron_right));
    // At the end edge, on the middle of the items (arrowCenter 50).
    expect(forward.dx, greaterThan(800 - _pad - 40));
    expect(forward.dy, _rowTop + 50);
    expect(_cursor(), SystemMouseCursors.click);

    await _click(tester, mouse, forward);
    expect(h.row!.offset, 7 * _stride);
    expect(tester.getTopLeft(find.text('item 7')).dx, _pad);
    expect(h.taps, isEmpty, reason: 'the arrow took the click');
    expect(_shown(tester, Icons.chevron_left), isTrue);

    await _click(tester, mouse, forward);
    expect(h.row!.offset, 14 * _stride);
    await _click(tester, mouse, forward);
    expect(h.row!.offset, 21 * _stride);

    // The last page stops at the end (30 × 110 − 10 + 40 − 800), and › hides.
    await _click(tester, mouse, forward);
    expect(h.row!.offset, 2530);
    expect(h.row!.position.maxScrollExtent, 2530);
    expect(_shown(tester, Icons.chevron_right), isFalse);
    expect(_shown(tester, Icons.chevron_left), isTrue);
    // The hidden arrow lets the item under it take the click.
    await _click(tester, mouse, forward);
    expect(h.taps, [29]);

    // Back from the end: whole items again (2530 is 23 items in, less 0.4).
    final back = tester.getCenter(_arrow(Icons.chevron_left));
    await _click(tester, mouse, back);
    expect(h.row!.offset, closeTo(16 * _stride, 0.01));
    await _click(tester, mouse, back);
    expect(h.row!.offset, closeTo(9 * _stride, 0.01));
    await _click(tester, mouse, back);
    await _click(tester, mouse, back);
    expect(h.row!.offset, 0);
    expect(_shown(tester, Icons.chevron_left), isFalse);
  }, variant: _desktop);

  testWidgets('a second click while it moves goes a page further', (
    tester,
  ) async {
    final h = await _pump(tester);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    final forward = tester.getCenter(_arrow(Icons.chevron_right));
    await mouse.moveTo(forward);
    await mouse.down(forward);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.down(forward);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(h.row!.offset, 14 * _stride);
  }, variant: _desktop);

  testWidgets('with Reduce motion, an arrow jumps', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final h = await _pump(tester);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(_arrow(Icons.chevron_right)));
    await mouse.down(tester.getCenter(_arrow(Icons.chevron_right)));
    await mouse.up();
    await tester.pump();
    expect(h.row!.offset, 7 * _stride);
  }, variant: _desktop);

  testWidgets('items of any width move by the view less its arrows', (
    tester,
  ) async {
    final h = await _pump(tester, fixed: false);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    await _click(tester, mouse, tester.getCenter(_arrow(Icons.chevron_right)));
    expect(h.row!.offset, 800 - 2 * (MarqueeSpace.xs + 40));
  }, variant: _desktop);

  testWidgets('in Arabic › sits at the left edge and still moves forward', (
    tester,
  ) async {
    final h = await _pump(tester, direction: TextDirection.rtl);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    expect(_shown(tester, Icons.chevron_right), isTrue);
    final forward = tester.getCenter(_arrow(Icons.chevron_right));
    expect(forward.dx, lessThan(_pad + 40));
    // The icon mirrors with the direction, so it points left, the way the
    // row goes.
    expect(Icons.chevron_right.matchTextDirection, isTrue);

    await _click(tester, mouse, forward);
    expect(h.row!.offset, 7 * _stride);
    // Item 7 now starts at the right-hand gutter.
    expect(tester.getTopRight(find.text('item 7')).dx, closeTo(800 - _pad, 1));
    final back = tester.getCenter(_arrow(Icons.chevron_left));
    expect(back.dx, greaterThan(800 - _pad - 40));
  }, variant: _desktop);

  testWidgets('a list that grows or shrinks updates its arrows', (
    tester,
  ) async {
    final h = _Harness();
    await _pump(tester, count: 3, harness: h);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    expect(_shown(tester, Icons.chevron_right), isFalse, reason: 'all fit');
    await _pump(tester, count: 30, harness: h);
    await tester.pumpAndSettle();
    expect(_shown(tester, Icons.chevron_right), isTrue);
  }, variant: _desktop);

  testWidgets('the arrows are the mouse\'s: Tab and screen readers skip '
      'them', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    expect(_shown(tester, Icons.chevron_right), isTrue);
    expect(
      find.descendant(
        of: find.byType(ExcludeSemantics),
        matching: _arrow(Icons.chevron_right),
      ),
      findsOneWidget,
    );
    for (var i = 0; i < 10; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      expect(
        focused == null ||
            find
                .ancestor(
                  of: find.byElementPredicate((e) => e == focused),
                  matching: find.byType(IconButton),
                )
                .evaluate()
                .isEmpty,
        isTrue,
      );
    }
    semantics.dispose();
  }, variant: _desktop);

  testWidgets('the mouse coming onto a row rebuilds the arrows and the item '
      'under it, not the row (rule 4)', (tester) async {
    await _pump(tester);
    final mouse = await _mouse(tester);
    final rebuilt = <Element>[];
    debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await mouse.moveTo(tester.getCenter(find.text('item 2')));
    await tester.pumpAndSettle();
    expect(_shown(tester, Icons.chevron_right), isTrue);
    await mouse.moveTo(const Offset(400, 550));
    await tester.pumpAndSettle();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt.where((e) => e.widget is ListView), isEmpty);
    expect(rebuilt.where((e) => e.widget is DesktopRowScroller), isEmpty);
    // In and out of item 2.
    expect(rebuilt.where((e) => e.widget is Pressable).length, 2);
  }, variant: _desktop);

  testWidgets('a mouse drag scrolls the row and opens nothing', (tester) async {
    final h = await _pump(tester);
    final mouse = await _mouse(tester);
    final start = tester.getCenter(find.text('item 2'));
    await mouse.moveTo(start);
    await mouse.down(start);
    await tester.pump();
    // The first move past the slop starts the drag (and is the slop).
    for (var i = 0; i < 6; i++) {
      await mouse.moveBy(const Offset(-10, 0));
      await tester.pump();
    }
    expect(h.row!.offset, 50);
    expect(_cursor(), SystemMouseCursors.grabbing);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(h.taps, isEmpty);
    expect(h.row!.offset, greaterThanOrEqualTo(50));
    // The hand again once it's over an item.
    await mouse.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(_cursor(), SystemMouseCursors.click);
  }, variant: _desktop);

  testWidgets('a click that wobbles less than the slop is still a click', (
    tester,
  ) async {
    final h = await _pump(tester);
    final mouse = await _mouse(tester);
    final at = tester.getCenter(find.text('item 2'));
    await mouse.moveTo(at);
    await mouse.down(at);
    await tester.pump();
    await mouse.moveBy(const Offset(-mouseDragSlop + 1, 2));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(h.taps, [2]);
    expect(h.row!.offset, 0);
  }, variant: _desktop);

  testWidgets('in Arabic, dragging right goes forward', (tester) async {
    final h = await _pump(tester, direction: TextDirection.rtl);
    final mouse = await _mouse(tester);
    final start = tester.getCenter(find.text('item 2'));
    await mouse.moveTo(start);
    await mouse.down(start);
    for (var i = 0; i < 6; i++) {
      await mouse.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    expect(h.row!.offset, 50);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(h.taps, isEmpty);
  }, variant: _desktop);

  testWidgets('the plain wheel scrolls the page, Shift+wheel the row', (
    tester,
  ) async {
    final h = await _pump(tester);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pump();
    await _wheel(tester, 100);
    await tester.pumpAndSettle();
    expect(h.page.offset, 100);
    expect(h.row!.offset, 0);

    // Back up, then the row with Shift.
    await _wheel(tester, -100);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await mouse.moveTo(_inRow);
    await _wheel(tester, 100);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(h.page.offset, 0);
    expect(h.row!.offset, 100);
  }, variant: _desktop);

  testWidgets('a row on its page\'s backdrop: › sits on a band of it', (
    tester,
  ) async {
    await _pump(tester, backdrop: MarqueeColors.night);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_inRow);
    await tester.pumpAndSettle();
    final band = find.ancestor(
      of: _arrow(Icons.chevron_right),
      matching: find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == MarqueeColors.night,
      ),
    );
    expect(band, findsOneWidget);
    final rect = tester.getRect(band);
    expect(rect.right, 800);
    expect(rect.height, _rowHeight);
    expect(rect.width, MarqueeSpace.xs + 40 + MarqueeSpace.s);
  }, variant: _desktop);

  testWidgets('phones get the list alone', (tester) async {
    final h = await _pump(tester);
    expect(find.byType(IconButton), findsNothing);
    expect(find.byType(MouseDragScroll), findsNothing);
    // A touch drag scrolls it, as before.
    await tester.drag(find.text('item 2'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(h.row!.offset, greaterThan(0));
    expect(h.taps, isEmpty);
  });
}
