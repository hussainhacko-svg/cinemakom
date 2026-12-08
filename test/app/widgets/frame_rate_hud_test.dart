// The frame rate over every page (docs/DESKTOP.md §8.11): off by default,
// a burst of frames summed up on screen and in the activity log, and
// nothing drawn when nothing moves.

import 'package:cinemakom/app/l10n/app_localizations.dart';
import 'package:cinemakom/app/widgets/frame_rate_hud.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, {required bool show}) =>
    tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FrameRateHud(
          show: show,
          child: const ColoredBox(color: Color(0xFF000000)),
        ),
      ),
    );

/// Frames at these times (ms), each built in 2 ms and drawn in 5 ms, as
/// the engine reports them.
void _report(List<double> at) {
  SchedulerBinding.instance.platformDispatcher.onReportTimings!([
    for (final ms in at)
      FrameTiming(
        vsyncStart: (ms * 1000).round(),
        buildStart: (ms * 1000).round(),
        buildFinish: (ms * 1000).round() + 2000,
        rasterStart: (ms * 1000).round() + 2000,
        rasterFinish: (ms * 1000).round() + 7000,
        rasterFinishWallTime: (ms * 1000).round() + 7000,
      ),
  ]);
}

void main() {
  // The frames' clock, in microseconds.
  var clock = 0;
  setUp(() => FrameRateHud.now = () => clock);
  tearDown(() => clock = 0);

  testWidgets('hidden unless asked for', (tester) async {
    await _pump(tester, show: false);
    expect(find.textContaining('fps'), findsNothing);
    await _pump(tester, show: true);
    expect(find.textContaining('fps'), findsOneWidget);
  });

  testWidgets('a burst: its fps, frame gaps, work and wheel, on screen '
      'and in the log', (tester) async {
    await _pump(tester, show: true);
    // A notch before the burst, long before: not part of it.
    clock = -2000000;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(100, 100),
        scrollDelta: Offset(0, 200),
      ),
    );
    clock = 0;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(100, 100),
        scrollDelta: Offset(0, 80),
      ),
    );
    clock = 40000;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        timeStamp: Duration(milliseconds: 40),
        position: Offset(100, 100),
        scrollDelta: Offset(0, 80),
      ),
    );
    // 60 fps, but one frame shown twice (33.3 ms).
    _report([for (var i = 0; i < 30; i++) i * 16.667, 30 * 16.667 + 16.667]);
    await tester.pump();
    // 30 gaps over 516.7 ms.
    expect(find.text('58 fps · screen 60 Hz'), findsOneWidget);
    expect(
      find.textContaining('16.7 ms apart, longest 33.3 · 1 late'),
      findsOneWidget,
    );
    expect(find.text('Longest build 2.0 ms, raster 5.0 ms'), findsOneWidget);
    expect(
      find.text('Wheel: 2 events of 80.0 px, 40.0 ms apart'),
      findsOneWidget,
    );

    // The burst ends after a quiet spell: one log line.
    await tester.pump(const Duration(seconds: 2));
    final lines = EventLog.instance.recent.where((e) => e.tag == 'perf');
    expect(lines, hasLength(1));
    expect(lines.single.message, contains('31 frames'));
    expect(lines.single.message, contains('17×29 33×1, 1 late'));
    expect(lines.single.message, contains('wheel 2 events of 80.0 px'));
  });

  testWidgets('a lone frame (its own update) is no burst: nothing changes', (
    tester,
  ) async {
    await _pump(tester, show: true);
    _report([0, 16.667, 33.333]);
    await tester.pump(const Duration(seconds: 2));
    _report([5000]);
    await tester.pump(const Duration(seconds: 2));
    expect(
      EventLog.instance.recent.where((e) => e.tag == 'perf'),
      hasLength(1),
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
