import 'package:cinemakom/app/widgets/pressable.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';

/// Android draws the app under its navigation bar (edge to edge): this tall
/// a bar, in dp, like the phone's three buttons.
const navigationBar = 48.0;
const height = 844.0;

void main() {
  /// The phone, with the navigation bar at the bottom of the screen.
  Future<void> pumpPhone(WidgetTester tester) async {
    await pumpApp(tester, height: height);
    tester.view
      ..viewPadding = const FakeViewPadding(bottom: navigationBar * 3)
      ..padding = const FakeViewPadding(bottom: navigationBar * 3);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    await tester.tap(findTab('Settings'));
    await tester.pumpAndSettle();
  }

  /// Where the row of the choice [label] is on screen.
  Rect rowOf(WidgetTester tester, String label) => tester.getRect(
    find
        .ancestor(of: find.text(label).last, matching: find.byType(Pressable))
        .first,
  );

  // Every picker is showChoicePicker: the language (its last row was half
  // under the bar on the phone, 2026-12-10), the quality, and the rest.
  for (final (picker, choices) in [
    ('Language', ['English', 'العربية']),
    ('Default quality', ['2160p · 4K', '360p']),
  ]) {
    testWidgets('$picker: every choice ends above the navigation bar', (
      tester,
    ) async {
      await pumpPhone(tester);
      await tester.tap(find.text(picker));
      await tester.pumpAndSettle();
      for (final choice in choices) {
        expect(
          rowOf(tester, choice).bottom,
          lessThanOrEqualTo(height - navigationBar),
          reason: '$choice is under the navigation bar',
        );
      }
    });
  }
}
