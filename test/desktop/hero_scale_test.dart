// The Home hero beside its banner on a wide window (docs/DESKTOP.md §8.9):
// every title is one size, set by the banner's height, and the eyebrow and
// meta grow a little with it. Each test runs as Linux and Windows.

import 'package:cinemakom/app/theme/marquee_colors.dart';
import 'package:cinemakom/features/home/widgets/hero_title.dart';
import 'package:cinemakom/features/home/widgets/home_hero.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

/// The sizes the hero's titles are given.
Set<double> _titleSizes(WidgetTester tester) => {
  for (final t in tester.widgetList<HeroTitle>(find.byType(HeroTitle)))
    t.style.fontSize!,
};

void main() {
  test('the small text grows by half the content, at most 1.3×', () {
    expect(heroTextScale(900), 1);
    expect(heroTextScale(952), 1);
    expect(heroTextScale(1428), closeTo(1.25, 0.001));
    expect(heroTextScale(2232), 1.3);
  });

  for (final (width, height) in [(1280.0, 800.0), (2560.0, 1440.0)]) {
    testWidgets('beside the banner at ${width.round()} wide, every title is '
        'one size, set beside', (tester) async {
      await pumpApp(tester, width: width, height: height, devicePixelRatio: 1);
      // The hero's content: its width less the two page gutters.
      final hero = tester.getSize(find.byType(HomeHero)).width;
      final size = heroTitleSizeFor(hero - 2 * MarqueeSpace.pageGutter(width));
      // 57 px at 1280 since the top bar replaced the rail (2026-12-08).
      // Past the 1280 dp page width (2026-12-11) the hero stops growing, so
      // a 2560 window gets about the same.
      expect(size, inInclusiveRange(50, 65));
      expect(_titleSizes(tester), {size});
      expect(
        tester
            .widgetList<HeroTitle>(find.byType(HeroTitle))
            .every((t) => t.beside),
        isTrue,
      );
    }, variant: _desktop);
  }

  testWidgets('a phone keeps its own title fitting', (tester) async {
    await pumpApp(tester);
    expect(_titleSizes(tester), {58});
    expect(
      tester.widgetList<HeroTitle>(find.byType(HeroTitle)).any((t) => t.beside),
      isFalse,
    );
  });
}
