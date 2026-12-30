import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/features/player/widgets/subtitle_layer.dart';
import 'package:cinemakom/features/player/sync_hold.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const low = SubtitlePosition.low;
  const normal = SubtitlePosition.normal;
  const high = SubtitlePosition.high;
  double bottom(Size screen, SubtitlePosition at, [double? ratio]) =>
      SubtitleLayer.bottomFor(screen, at, aspectRatio: ratio);

  test('Low, Normal and High are the same part of the picture anywhere', () {
    const phone = Size(844, 390), tv = Size(960, 540), pc = Size(2560, 1440);
    expect([bottom(phone, low), bottom(phone, normal)], [8, 32]);
    expect(bottom(tv, normal), closeTo(32.4, 0.01));
    expect(bottom(pc, low), closeTo(28.8, 0.01));
    expect(bottom(pc, normal), closeTo(86.4, 0.01));
    expect(bottom(phone, high), 78);
    expect(bottom(pc, high), 288);
  });

  test('High is above what is in the picture, not in its black bar', () {
    // A 2:1 film on a 16:9 screen has bars of 60 of 1080.
    expect(bottom(const Size(1920, 1080), high, 2), closeTo(60 + 192, 0.01));
    // A 16:9 picture in a tall window.
    expect(bottom(const Size(1280, 1440), high, 16 / 9), 360 + 144);
    // Fill covers the screen.
    expect(bottom(const Size(1920, 1080), high), 216);
  });

  testWidgets('Box: one box behind the lines, none without lines', (
    tester,
  ) async {
    final lines = ValueNotifier(const <String>[]);
    addTearDown(lines.dispose);
    Future<void> pump(SubtitleBackground background) => tester.pumpWidget(
      MaterialApp(
        home: SubtitleLayer(
          lines: lines,
          lifted: false,
          background: background,
        ),
      ),
    );
    final box = find.descendant(
      of: find.byType(SubtitleLayer),
      matching: find.byType(DecoratedBox),
    );
    await pump(SubtitleBackground.box);
    expect(box, findsNothing);
    lines.value = const ['One', 'Two'];
    await tester.pump();
    expect(box, findsOneWidget);
    // No outline in the box: each line is drawn once.
    expect(find.text('One'), findsOneWidget);
    await pump(SubtitleBackground.outline);
    expect(box, findsNothing);
    expect(find.text('One'), findsNWidgets(2));
  });

  test('a held Sync button repeats, then goes faster, until let go', () {
    fakeAsync((async) {
      var moved = Duration.zero;
      final hold = SyncHold((step) => moved += step);
      void wait(int ms) => async.elapse(Duration(milliseconds: ms));
      hold.start(later: true);
      wait(300);
      expect(hold.stop(), isFalse, reason: 'a short press is a press');
      wait(5000);
      expect(moved, Duration.zero);

      hold.start(later: true);
      wait(400 + 1900);
      expect(moved, const Duration(seconds: 2));
      wait(200);
      expect(moved, const Duration(seconds: 3));
      expect(hold.stop(), isTrue);
      wait(5000);
      expect(moved, const Duration(seconds: 3));

      hold.start(later: false);
      wait(450);
      expect(moved, const Duration(milliseconds: 2900));
      hold.stop();
      expect(async.pendingTimers, isEmpty);
    });
  });

  double medium(double width, double height) =>
      SubtitleLayer.fontSizeFor(Size(width, height), 1);

  test('subtitles are the same part of the picture on every screen', () {
    expect(medium(844, 390), 19.5); // a phone on its side
    expect(medium(960, 540), 27); // a TV
    expect(medium(1920, 1080), 54);
    expect(medium(2560, 1440), 72); // no cap on a big monitor
    expect(medium(3840, 2160), 108);
  });

  test('a tall window sizes them by its picture, a small one keeps 16', () {
    expect(medium(1280, 1440), 36);
    expect(medium(480, 270), 16);
  });

  test('five sizes, each about 1.2 times the last; the old three kept', () {
    const sizes = SubtitleSize.values;
    expect(
      {for (final s in sizes.skip(1).take(3)) s.name: s.scale},
      {'small': 0.85, 'medium': 1.0, 'large': 1.2},
    );
    for (final (i, s) in sizes.skip(1).indexed) {
      expect(s.scale / sizes[i].scale, closeTo(1.2, 0.03));
      expect(sizes[i].step(1), s);
      expect(s.step(-1), sizes[i]);
    }
    expect(sizes.first.step(-1), isNull);
    expect(sizes.last.step(1), isNull);
  });
}
