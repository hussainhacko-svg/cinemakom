import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_request.dart';
import 'package:cinemakom/tv/tv_app.dart';
import 'package:cinemakom/tv/tv_router.dart';

import '../../helpers/app_harness.dart';
import 'fake_engine.dart';

// With the controls hidden the app draws nothing as the video plays: a
// redraw nobody sees still presents the whole window over the film
// (docs/TV.md §9).

const _movie = PlaybackRequest(item: MediaItem(id: '3119279'));

Future<void> _hiddenDrawsNothing(WidgetTester tester, FakeEngine engine) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  engine.emitReady(at: const Duration(minutes: 10));
  await tester.pumpAndSettle();

  // Shown, the clocks and the bar follow the video.
  expect(find.text('10:00'), findsOneWidget);
  engine.emitPosition(const Duration(minutes: 10, seconds: 1));
  expect(tester.binding.hasScheduledFrame, isTrue);
  await tester.pumpAndSettle();
  expect(find.text('10:01'), findsOneWidget);

  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
  for (var ms = 0; ms < 3000; ms += 100) {
    engine.emitPosition(Duration(minutes: 11, milliseconds: ms));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '$ms ms');
  }
}

void main() {
  testWidgets('phone: hidden controls draw nothing', (tester) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(routerProvider)
        .push('/watch/3119279', extra: _movie);
    await _hiddenDrawsNothing(tester, engine);

    // Shown again, they're where the video is.
    await tester.tapAt(const Offset(422, 100));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('11:02'), findsOneWidget);
  });

  testWidgets('TV: hidden controls draw nothing', (tester) async {
    final engine = FakeEngine();
    await pumpApp(
      tester,
      tv: true,
      engine: engine,
      store: MemoryPreferenceStore({PreferenceKeys.language: 'en'}),
    );
    ProviderScope.containerOf(tester.element(find.byType(TvApp)))
        .read(tvRouterProvider)
        .push('/watch/3119279', extra: _movie);
    await _hiddenDrawsNothing(tester, engine);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('11:02'), findsOneWidget);
  });
}
