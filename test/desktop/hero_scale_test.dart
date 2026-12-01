// The Home hero's text grows with its banner on a wide window (the owner's
// choice, 2026-12-01): beside a 1339-wide banner on a 2560 monitor at
// 100 %, a 58 px title looked lost. Each test runs as Linux and Windows.

import 'package:cinemakom/features/home/widgets/hero_title.dart';
import 'package:cinemakom/features/home/widgets/home_hero.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

/// The size the hero's titles are given (before [fitHeroTitle] picks a
/// step for a long one).
double _titleSize(WidgetTester tester) =>
    tester.widget<HeroTitle>(find.byType(HeroTitle).first).style.fontSize!;

void main() {
  test('the scale: none up to a 1280 window, in proportion, at most 1.6', () {
    expect(heroTextScale(900), 1);
    expect(heroTextScale(952), 1);
    expect(heroTextScale(1190), closeTo(1.25, 0.001));
    expect(heroTextScale(2232), 1.6);
  });

  for (final (width, height, size) in [
    (1280.0, 800.0, 58.0), // the extended rail's first width: as before
    (2560.0, 1440.0, 58 * 1.6), // a 2k monitor at 100 %
  ]) {
    testWidgets('the title beside the banner at ${width.round()} wide is '
        '${size.toStringAsFixed(1)}', (tester) async {
      await pumpApp(tester, width: width, height: height, devicePixelRatio: 1);
      expect(_titleSize(tester), closeTo(size, 0.01));
    }, variant: _desktop);
  }

  testWidgets('a phone keeps the title size', (tester) async {
    await pumpApp(tester);
    expect(_titleSize(tester), 58);
  });
}
