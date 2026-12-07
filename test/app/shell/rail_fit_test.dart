// The phone and tablet rail fits short windows: a phone held sideways is
// ~360 dp tall, and with the mark on top the fifth tab (Settings) fell off
// the bottom, out of reach (seen on the OnePlus, 2026-12-07, in the release
// APK's landscape screenshot, tool/android_smoke.py). Short windows leave
// the mark out, and the rail scrolls when a big font still doesn't fit.

import 'package:cinemakom/app/brand/cinemakom_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

const _tabs = ['Home', 'Search', 'Library', 'Downloads', 'Settings'];

/// Pumps the app sideways at 844 × 390 dp with the phone's 32 dp status bar.
Future<void> _landscape(WidgetTester tester) async {
  await pumpApp(tester, width: 844, height: 390);
  tester.view.padding = const FakeViewPadding(top: 32 * 3);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a phone held sideways shows all five tabs, no mark', (
    tester,
  ) async {
    await _landscape(tester);
    final rail = find.byType(NavigationRail);
    expect(rail, findsOneWidget);
    expect(
      find.descendant(of: rail, matching: find.byType(CinemakomMark)),
      findsNothing,
    );
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    for (final tab in _tabs) {
      final r = tester.getRect(
        find.descendant(of: rail, matching: find.text(tab)),
      );
      expect(
        r.bottom,
        lessThanOrEqualTo(screen.height),
        reason: '$tab is cut off',
      );
    }
    await tester.tap(
      find.descendant(of: rail, matching: find.text('Settings')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsWidgets);
  });

  testWidgets('a tablet keeps the mark', (tester) async {
    await pumpApp(tester, width: 1024, height: 768);
    expect(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.byType(CinemakomMark),
      ),
      findsOneWidget,
    );
  });

  testWidgets('when the tabs still don\'t fit, the rail scrolls to Settings', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.15;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // Shorter than any phone, with a bigger font: the tabs can't all fit.
    await pumpApp(tester, width: 844, height: 300);
    await tester.pumpAndSettle();
    final rail = find.byType(NavigationRail);
    final settings = find.descendant(of: rail, matching: find.text('Settings'));
    await tester.dragUntilVisible(
      settings,
      find.descendant(of: rail, matching: find.byType(Scrollable)),
      const Offset(0, -60),
    );
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsWidgets);
  });
}
