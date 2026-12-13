// The phone's screens lay out with the user's bigger text sizes (Android's
// font size setting): nothing overflows on Home, a genre grid, Search,
// Library, Downloads, Settings or a title page. Poster cards overflowed by
// 3 dp at "Large" (1.3×) when their text room was a fixed 44 dp (found
// 2026-12-07).

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

Future<void> _push(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(location);
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.3, 1.5, 2.0]) {
    testWidgets('nothing overflows at $scale× text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester);
      for (final icon in [
        Icons.search,
        Icons.video_library_outlined,
        Icons.download_outlined,
        Icons.settings_outlined,
        Icons.home_outlined,
      ]) {
        await tester.tap(find.byIcon(icon).first);
        await tester.pumpAndSettle();
      }
      await _push(tester, '/home/genre/1');
      await _push(tester, '/home/title/3119279');
      // The cast row is under the fold: built only once it's scrolled to.
      final role = find.text('Director');
      await tester.scrollUntilVisible(
        role,
        200,
        scrollable: find
            .ancestor(
              of: find.text('Trailer'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      // On one line: a role broken in two overflowed the row at 2×.
      expect(
        tester.renderObject<RenderParagraph>(
          find.descendant(of: role, matching: find.byType(RichText)),
        ),
        isA<RenderParagraph>().having(
          (p) => p.size.height,
          'height',
          lessThan(11 * scale * 1.35 * 1.5),
        ),
      );
      await _push(tester, '/home/title/4328');
    });
  }
}
