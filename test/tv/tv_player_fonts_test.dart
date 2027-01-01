// The player's subtitle panel with the app's real fonts: in Arabic, Reset
// was cut short on the TV ("إعادة ال…", 2027-01-01), which the test font,
// wider than any real one, can't tell.

import 'dart:convert';

import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_request.dart';
import 'package:cinemakom/tv/tv_app.dart';
import 'package:cinemakom/tv/tv_router.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/player/fake_engine.dart';
import '../helpers/app_harness.dart';
import 'tv_driver.dart';

void main() {
  setUpAll(() async {
    final manifest = await rootBundle.loadString('FontManifest.json');
    for (final family in json.decode(manifest) as List) {
      final loader = FontLoader(family['family'] as String);
      for (final font in family['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  for (final (language, chip, reset) in [
    ('en', 'Subtitles: Arabic', 'Reset'),
    ('ar', 'الترجمة: العربية', 'إعادة الضبط'),
  ]) {
    testWidgets('Reset shows its whole name ($language)', (tester) async {
      final engine = FakeEngine();
      await pumpApp(
        tester,
        tv: true,
        engine: engine,
        api: fixtureApi(),
        store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      );
      const request = PlaybackRequest(item: MediaItem(id: '3119279'));
      ProviderScope.containerOf(tester.element(find.byType(TvApp)))
          .read(tvRouterProvider)
          .push('/watch/${request.videoId}', extra: request);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      engine.emitReady(
        at: const Duration(minutes: 10),
        duration: const Duration(hours: 2),
      );
      await engine.pause();
      await tester.pumpAndSettle();

      final tv = TvDriver(tester);
      await tv.focusLabel(chip);
      await tv.ok();
      final text = tester.renderObject<RenderParagraph>(find.text(reset));
      expect(text.didExceedMaxLines, isFalse);
    });
  }
}
