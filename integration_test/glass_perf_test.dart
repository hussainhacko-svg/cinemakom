// What the tab bar's liquid glass costs (DESIGN.md §5): Home scrolled the
// same way three times, with the glass, solid, then with the glass again,
// in one run on a phone (profile mode, live API).
//
//   fvm flutter drive --profile --no-dds -d <android-device-id> \
//     --driver=test_driver/perf_driver.dart \
//     --target=integration_test/glass_perf_test.dart
//
// It installs "Cinemakom Dev" (profile builds have the .dev package), never
// the release app. The driver prints UI (build) and raster times per
// scenario against the display's frame budget (8.3 ms at 120 Hz); `glass`
// says whether the phone could run the glass and whether the frame watch
// turned it off.
import 'dart:ui' as ui;

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/widgets/liquid_glass.dart';
import 'package:cinemakom/main.dart' show noRetry;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  Future<void> wait(int ms) => binding.delayed(Duration(milliseconds: ms));

  testWidgets('the liquid glass against the solid bar', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(retry: noRetry, child: CinemakomApp()),
    );
    // Startup, the first-launch language choice (a fresh install), and
    // Home's first rows.
    await wait(3000);
    // Only the language screen's button: Cinemakom Dev keeps its data
    // between runs, and Home has filled buttons too (Play).
    final welcome = find.widgetWithText(FilledButton, 'Continue');
    if (welcome.evaluate().isNotEmpty) {
      await tester.tap(welcome);
    }
    await wait(5000);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CinemakomApp)),
    );
    final glass = container.read(liquidGlassProvider.notifier);
    final home = find.byType(CustomScrollView).first;

    Future<void> scroll(String key) => binding.watchPerformance(() async {
      for (var i = 0; i < 10; i++) {
        await tester.fling(home, Offset(0, i.isEven ? -900 : 900), 5000);
        await wait(700);
      }
    }, reportKey: key);

    final mode = container.read(liquidGlassProvider);
    final supported = mode != LiquidGlassMode.unsupported;
    final on = supported ? LiquidGlassMode.on : mode;
    // One round first, so every poster is loaded and decoded before the
    // rounds that count.
    await scroll('warm_up');
    glass.debugSet(on);
    await wait(1000);
    await scroll('home_scroll_glass');
    glass.debugSet(supported ? LiquidGlassMode.off : mode);
    await wait(1000);
    await scroll('home_scroll_solid');
    glass.debugSet(on);
    await wait(1000);
    await scroll('home_scroll_glass_again');
    binding.reportData!['glass'] = {
      'shader_filter_supported': ui.ImageFilter.isShaderFilterSupported,
      'glass_on_this_device': supported,
      'at_the_end': container.read(liquidGlassProvider).name,
    };
  });
}
