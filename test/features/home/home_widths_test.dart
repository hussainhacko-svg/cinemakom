// Home lays out at every tablet and window width. The hero carousel's loop
// started at page 10,000, ~8 million px in: at some widths the page view
// lost precision and failed its layout check (608, 984, 1024 and 1064 dp;
// found 2026-12-07). A coarse sweep plus the widths that failed.

import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';

void main() {
  final widths = {
    for (var w = 600.0; w <= 1400; w += 40) w,
    608.0,
    984.0,
    1024.0,
    1064.0,
  }.toList()..sort();
  for (final w in widths) {
    testWidgets('Home lays out at $w dp wide', (tester) async {
      await pumpApp(tester, width: w, height: 768, devicePixelRatio: 2);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
