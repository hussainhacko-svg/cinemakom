// Frame times of the desktop app under a mouse (docs/DESKTOP.md §6, K6):
// the wheel scrolling Home with the pointer resting in the gutter (nothing
// to hover: the control) and over the posters (each one hovers as it
// passes under), the pointer sweeping along a row, the row's arrows,
// a deep poster grid under the wheel, and right-click menus. Live API,
// profile mode, the app's real settings and library (nothing is changed).
//
//   fvm flutter drive --profile -d linux \
//     --driver=test_driver/perf_driver.dart \
//     --target=integration_test/desktop_perf_test.dart
//
// Flutter draws at 60 Hz on the Linux machines (also this PC's 200 Hz
// screen), so the budget is 16.7 ms. Without the driver (the profile
// bundle run by itself, say on the laptop over SSH) it prints one
// `PERF_JSON` line with the same numbers. Keep the real mouse still while
// it runs.
import 'dart:convert';
import 'dart:io';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/navigation.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/app/widgets/row_scroller.dart';
import 'package:cinemakom/data/paging/media_sources.dart';
import 'package:cinemakom/features/onboarding/language_screen.dart';
import 'package:cinemakom/main.dart' show noRetry;
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _hz = 60;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  Future<void> wait(int ms) => binding.delayed(Duration(milliseconds: ms));

  testWidgets('the mouse keeps the desktop within the frame budget', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(retry: noRetry, child: CinemakomApp()),
    );
    await wait(3000);
    // A fresh settings file: the first-launch language choice.
    final welcome = find.descendant(
      of: find.byType(LanguageScreen),
      matching: find.byType(FilledButton),
    );
    if (welcome.evaluate().isNotEmpty) await tester.tap(welcome.first);
    await wait(6000);
    final router = ProviderScope.containerOf(
      tester.element(find.byType(Router<Object>)),
    ).read(routerProvider);

    // One mouse for the whole run, as a real one is.
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    Future<void> send(PointerEvent e) async => tester.sendEventToBinding(e);
    await send(mouse.addPointer(location: const Offset(5, 5)));
    Future<void> moveTo(Offset at) => send(mouse.hover(at));
    Future<void> wheel(int notches, {double step = 100}) async {
      for (var i = 0; i < notches.abs(); i++) {
        await send(mouse.scroll(Offset(0, notches > 0 ? step : -step)));
        await wait(40);
      }
    }

    Future<void> click(Offset at, {int buttons = kPrimaryButton}) async {
      await moveTo(at);
      await wait(120);
      await send(mouse.down(at, buttons: buttons));
      await wait(60);
      await send(mouse.up());
    }

    final size = tester.getSize(find.byType(CinemakomApp));
    // The first row of posters (Continue watching, when there is one, has
    // cards).
    for (var i = 0; i < 30 && find.byType(PosterCard).evaluate().isEmpty; i++) {
      await wait(500);
    }
    final firstRow = find
        .ancestor(
          of: find.byType(PosterCard).first,
          matching: find.byType(DesktopRowScroller),
        )
        .first;
    final firstPoster = find
        .descendant(of: firstRow, matching: find.byType(PosterCard))
        .first;
    final posterX = tester.getCenter(firstPoster).dx + 60;
    // The page's gutter, between the window's edge and the posters.
    final gutterX = tester.getRect(firstPoster).left - 12;
    final y = size.height / 2;

    await moveTo(Offset(gutterX, y));
    await binding.watchPerformance(() async {
      await wheel(30);
      await wheel(-30);
    }, reportKey: 'home_wheel_gutter');

    await moveTo(Offset(posterX, y));
    await binding.watchPerformance(() async {
      await wheel(30);
      await wheel(-30);
    }, reportKey: 'home_wheel_posters');

    // Back at the top: the first row under the pointer, swept across.
    final row = tester.getRect(firstRow);
    await binding.watchPerformance(() async {
      for (var pass = 0; pass < 3; pass++) {
        for (var x = row.left; x < row.right; x += 12) {
          await moveTo(Offset(x, row.top + row.height * 0.35));
          await wait(16);
        }
        for (var x = row.right; x > row.left; x -= 12) {
          await moveTo(Offset(x, row.top + row.height * 0.35));
          await wait(16);
        }
      }
    }, reportKey: 'row_hover_sweep');

    await binding.watchPerformance(() async {
      for (final icon in [Icons.chevron_right, Icons.chevron_left]) {
        for (var i = 0; i < 4; i++) {
          await moveTo(row.center);
          await wait(250);
          final arrow = find.descendant(
            of: firstRow,
            matching: find.byIcon(icon),
          );
          if (arrow.evaluate().isEmpty) break;
          await click(tester.getCenter(arrow));
          await wait(450);
        }
      }
    }, reportKey: 'row_arrows');

    await binding.watchPerformance(() async {
      for (var i = 0; i < 8; i++) {
        final poster = find
            .descendant(of: firstRow, matching: find.byType(PosterCard))
            .at(i % 3);
        await click(tester.getCenter(poster), buttons: kSecondaryButton);
        await wait(400);
        // A click outside closes it.
        await click(Offset(size.width - 20, 20));
        await wait(300);
      }
    }, reportKey: 'right_click_menus');

    router.push(
      '${AppRoutes.home}/list',
      extra: const MediaListArgs(title: 'Featured', source: FeaturedSource()),
    );
    await wait(4000);
    await moveTo(Offset(posterX, y));
    await binding.watchPerformance(
      () => wheel(80),
      reportKey: 'grid_wheel_posters',
    );
    router.pop();
    await wait(1000);
    await send(mouse.removePointer());

    binding.reportData = {...?binding.reportData, 'frame_hz': _hz};
    stdout.writeln('PERF_JSON ${jsonEncode(_summary(binding.reportData!))}');
  });
}

/// Each scenario's frame count and UI and raster times (ms), and how many
/// frames went over the budget: the driver's numbers, for a run without it.
Map<String, Object> _summary(Map<String, dynamic> data) {
  const budgetUs = 1e6 / _hz;
  Map<String, num> stats(Object? list) {
    final us = [for (final t in (list as List? ?? const [])) (t as num)]
      ..sort();
    if (us.isEmpty) return const {};
    num at(double p) => us[((us.length - 1) * p).round()] / 1000;
    return {
      'avg': us.reduce((a, b) => a + b) / us.length / 1000,
      'p90': at(.9),
      'p99': at(.99),
      'max': us.last / 1000,
      'over': us.where((t) => t > budgetUs).length,
    };
  }

  return {
    'hz': _hz,
    for (final MapEntry(:key, :value) in data.entries)
      if (value is Map && value.containsKey('frame_build_times'))
        key: {
          'frames': (value['frame_build_times'] as List).length,
          'ui': stats(value['frame_build_times']),
          'raster': stats(value['frame_rasterizer_times']),
        },
  };
}
