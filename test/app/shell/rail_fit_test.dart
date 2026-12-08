// The tablet rail keeps the mark. A phone held sideways used to get a rail
// too, where Settings fell off the bottom (the OnePlus, 2026-12-07); since
// 2026-12-08 it keeps the phone's floating bar (floating_tab_bar_test.dart).

import 'package:cinemakom/app/brand/cinemakom_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

void main() {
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
}
