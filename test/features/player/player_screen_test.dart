import 'package:cinemakom/app/shell/floating_tab_bar.dart';
import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/playback_request.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/features/details/details_screen.dart';
import 'package:cinemakom/features/player/player_labels.dart';
import 'package:cinemakom/features/player/player_controller.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:cinemakom/features/player/widgets/chip_menus.dart';
import 'package:cinemakom/features/player/widgets/controls_overlay.dart';
import 'package:cinemakom/features/player/widgets/episodes_panel.dart';
import 'package:cinemakom/features/player/widgets/gesture_layer.dart';
import 'package:cinemakom/features/player/widgets/seek_bar.dart';
import 'package:cinemakom/features/player/widgets/seek_preview_frame.dart';
import 'package:cinemakom/features/player/widgets/skip_intro_button.dart';
import 'package:cinemakom/features/player/widgets/subtitle_layer.dart';
import 'package:cinemakom/features/player/widgets/up_next_card.dart';
import 'package:cinemakom/features/details/widgets/episode_list.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../fixture.dart';
import '../../helpers/app_harness.dart';
import '../../helpers/made_up_episodes.dart';
import '../../repositories/fake_api_client.dart';
import 'fake_engine.dart';

/// Details of the fixture movie, then Play.
Future<void> openMovie(WidgetTester tester, {String play = 'Play'}) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push('/home/title/3119279');
  await tester.pumpAndSettle();
  await tester.tap(find.text(play));
  // The player shows a BulbLoader while it opens: no pumpAndSettle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

FakeApiClient _withoutArabicSubtitles() {
  final files = {...fixture('subtitles_movie') as Map<String, dynamic>};
  files
    ..remove('arTranslationFile')
    ..remove('arTranslationFilePath')
    ..['translations'] = [
      for (final t in files['translations'] as List)
        if ((t as Map)['name'] != 'arabic') t,
    ];
  return fixtureApi([FakeApiClient.path('translationFiles/', files)]);
}

/// Friends Season 2 Episode 1 (the fixture has six episodes, one per
/// season), opened straight in the player.
Future<void> openEpisode(WidgetTester tester, {String id = '4401'}) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(
        '/watch/$id',
        extra: PlaybackRequest(
          item: const MediaItem(
            id: '4328',
            title: LocalizedText(en: 'Friends'),
            kind: VideoKind.series,
          ),
          episodeId: id,
        ),
      );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// The fade of the controls (Skip intro has its own).
final controlsFade = find.ancestor(
  of: find.byType(ControlsOverlay),
  matching: find.byType(AnimatedOpacity),
);

final choiceMenu = find.byWidgetPredicate((w) => w is ChoiceMenu);

void main() {
  testWidgets('opening the player makes one controller, kept until it closes', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    await tester.pump(const Duration(seconds: 2));

    List<String> lines() => [
      for (final e in EventLog.instance.recent)
        if (e.tag == 'player' && RegExp('^(open|close) ').hasMatch(e.message))
          e.message.split(' ').first,
    ];
    expect(lines(), ['open']);
  });

  testWidgets('Play opens the player full screen, and back returns', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);

    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(FloatingTabBar), findsNothing);
    expect(engine.opened.single.source.uri, contains('cdn.shabakaty.com'));

    engine.emitReady();
    await tester.pump();
    // Title, the quality chip (Settings: 1080p) and the subtitle chip.
    expect(find.text('Eve of Destruction'), findsOneWidget);
    expect(find.text('1080p'), findsOneWidget);
    expect(find.text('Arabic'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(PlayerScreen),
        matching: find.byTooltip('Back'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerScreen), findsNothing);
    expect(find.byType(DetailsScreen), findsOneWidget);
    expect(engine.disposed, isTrue);
  });

  testWidgets('controls hide while playing and come back on tap', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady();
    await tester.pump();

    double opacity() => tester.widget<AnimatedOpacity>(controlsFade).opacity;
    expect(opacity(), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(opacity(), 0);

    await tester.tapAt(const Offset(422, 195));
    await tester.pump();
    expect(opacity(), 1);

    // Paused: the controls stay, until a tap on the video hides them.
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump(const Duration(seconds: 5));
    expect(opacity(), 1);
    expect(find.byTooltip('Play'), findsOneWidget);
    await tester.tapAt(const Offset(120, 200)); // clear of the centre buttons
    // A tap on a side waits for a possible double tap first.
    await tester.pump(GestureLayer.doubleTapWindow);
    expect(opacity(), 0);
  });

  testWidgets('the clocks stand still while the controls are hidden', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady();
    await tester.pump();
    engine.emitPosition(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text('0:10'), findsOneWidget);

    // Hidden: a new second draws nothing. Each redraw of the window can make
    // a video frame miss its refresh (docs/PLAYER_PERF.md §6).
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<AnimatedOpacity>(controlsFade).opacity, 0);
    // (The seek bar asks for one last frame when the position first moves.)
    engine.emitPosition(const Duration(seconds: 11));
    await tester.pump();
    for (var second = 12; second <= 20; second++) {
      engine.emitPosition(Duration(seconds: second));
      await tester.idle();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '0:$second');
    }

    // Shown again: the right time at once.
    await tester.tapAt(const Offset(422, 120));
    await tester.pump(kDoubleTapTimeout);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<AnimatedOpacity>(controlsFade).opacity, 1);
    expect(find.text('0:20'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('the engine hears when the video is alone on screen, after the '
      'fade, and at once when something comes back over it', (tester) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    // Past the intro: its Skip button, pinned for 8 s, is over the video too.
    engine.emitReady(at: const Duration(minutes: 30));
    await tester.pump();
    expect(engine.videoAlone, isFalse, reason: 'the controls are up');

    // They hide 3 s in; the engine hears it once their fade is over.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<AnimatedOpacity>(controlsFade).opacity, 0);
    expect(engine.videoAlone, isFalse, reason: 'still fading');
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.videoAlone, isTrue);

    await tester.tapAt(const Offset(422, 195));
    await tester.pump();
    expect(engine.videoAlone, isFalse);

    // Back before the fade's end: it never says alone.
    await tester.pump(const Duration(seconds: 3, milliseconds: 100));
    await tester.tapAt(const Offset(422, 195));
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.videoAlone, isFalse);
  });

  testWidgets('a tap outside a menu closes it and hides the controls', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady();
    await tester.pump();

    await tester.tap(find.text('1080p'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(choiceMenu, findsOneWidget);

    await tester.tapAt(const Offset(120, 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(choiceMenu, findsNothing);
    final opacity = tester.widget<AnimatedOpacity>(controlsFade).opacity;
    expect(opacity, 0);
  });

  testWidgets('the quality menu switches at the current position', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady(at: const Duration(minutes: 3));
    await tester.pump();

    final chip = tester.getRect(
      find.ancestor(of: find.text('1080p'), matching: find.byType(TextButton)),
    );
    await tester.tap(find.text('1080p'));
    await tester.pump(const Duration(milliseconds: 400));
    // From 600 dp: a popover under the chip, not a sheet.
    expect(find.byType(BottomSheet), findsNothing);
    final menu = tester.getRect(choiceMenu.first);
    expect(menu.top, greaterThan(chip.bottom));
    expect(menu.right, closeTo(chip.right, 1));

    await tester.tap(find.text('720p').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(choiceMenu, findsNothing);
    expect(engine.opened, hasLength(2));
    expect(engine.opened.last.start, const Duration(minutes: 3));
  });

  testWidgets('the subtitle menu: sync, size, then another track', (
    tester,
  ) async {
    final engine = FakeEngine();
    final store = MemoryPreferenceStore({PreferenceKeys.language: 'en'});
    await pumpApp(
      tester,
      engine: engine,
      store: store,
      width: 844,
      height: 390,
    );
    await openMovie(tester);
    engine.emitReady();
    await tester.pump();

    await tester.tap(find.text('Arabic'));
    await tester.pump(const Duration(milliseconds: 400));
    final menu = find.byType(SubtitleMenu);
    expect(menu, findsOneWidget);
    expect(find.text('0 s'), findsOneWidget);

    await tester.tap(find.byTooltip('Show subtitles later'));
    await tester.pump();
    await tester.tap(find.byTooltip('Show subtitles later'));
    await tester.pump();
    await tester.tap(find.byTooltip('Show subtitles later'));
    await tester.pump();
    expect(find.text('+0.3 s'), findsOneWidget);
    expect(engine.subtitleDelay, const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Show subtitles earlier'));
    await tester.pump();
    expect(find.text('+0.2 s'), findsOneWidget);
    // Held, it repeats, and letting go isn't one more.
    final held = await tester.startGesture(
      tester.getCenter(find.byTooltip('Show subtitles later')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('+0.5 s'), findsOneWidget);
    await held.up();
    await tester.pump(const Duration(seconds: 1));
    expect(engine.subtitleDelay, const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Show subtitles later'));
    await tester.pump();
    expect(engine.subtitleDelay, const Duration(milliseconds: 600));
    // Scrolling the menu from the button doesn't.
    final scroll = await tester.startGesture(
      tester.getCenter(find.byTooltip('Show subtitles later')),
    );
    await scroll.moveBy(const Offset(0, -30));
    await tester.pump(const Duration(seconds: 2));
    await scroll.up();
    await tester.pump(const Duration(seconds: 1));
    expect(engine.subtitleDelay, const Duration(milliseconds: 600));
    await tester.ensureVisible(find.byTooltip('Bigger subtitles'));
    await tester.pump();

    // Size is the Settings value, and the Flutter layer follows it.
    expect(find.descendant(of: menu, matching: find.text('Medium')), findsOne);
    await tester.tap(find.byTooltip('Bigger subtitles'));
    await tester.pump();
    await tester.tap(find.byTooltip('Bigger subtitles'));
    await tester.pump();
    expect(store.values[PreferenceKeys.subtitleSize], 'extraLarge');
    // The biggest: + does nothing more.
    await tester.tap(find.byTooltip('Bigger subtitles'));
    await tester.pump();
    expect(store.values[PreferenceKeys.subtitleSize], 'extraLarge');
    await tester.tap(find.byTooltip('Smaller subtitles'));
    await tester.pump();
    expect(store.values[PreferenceKeys.subtitleSize], 'large');
    expect(engine.subtitleScale, 1.2);
    expect(tester.widget<SubtitleLayer>(find.byType(SubtitleLayer)).scale, 1.2);

    // Background and Position are Settings' too, seen at once.
    for (final choice in ['Box', 'High']) {
      final pill = find.descendant(of: menu, matching: find.text(choice));
      await tester.ensureVisible(pill);
      await tester.pump();
      await tester.tap(pill);
      await tester.pump();
    }
    expect(store.values[PreferenceKeys.subtitleBackground], 'box');
    expect(store.values[PreferenceKeys.subtitlePosition], 'high');
    final layer = tester.widget<SubtitleLayer>(find.byType(SubtitleLayer));
    expect(layer.background, SubtitleBackground.box);
    expect(layer.position, SubtitlePosition.high);

    // Direction: every line that way, as the file has it.
    engine.emitSubtitleText(['.مرحبا']);
    await tester.pump();
    TextDirection? shown(String line) =>
        tester.widget<Text>(find.text(line).first).textDirection;
    expect(shown('مرحبا.'), TextDirection.rtl);
    final leftToRight = find.descendant(
      of: menu,
      matching: find.text('Left to right'),
    );
    await tester.ensureVisible(leftToRight);
    await tester.pump();
    await tester.tap(leftToRight);
    await tester.pump();
    expect(shown('.مرحبا'), TextDirection.ltr);
    await tester.ensureVisible(find.text('Reset'));
    await tester.pump();

    // Playback goes on and the controls stay while the menu is open.
    await tester.pump(const Duration(seconds: 5));
    expect(menu, findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);

    await tester.tap(find.descendant(of: menu, matching: find.text('Reset')));
    await tester.pump();
    expect(engine.subtitleDelay, Duration.zero);

    final english = find.descendant(of: menu, matching: find.text('English'));
    await tester.ensureVisible(english);
    await tester.pump();
    await tester.tap(english);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(menu, findsNothing);
    expect(engine.subtitles.last!.language, 'en');
    expect(find.text('English'), findsOneWidget);
  });

  testWidgets('says when the default subtitle language is missing', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(
      tester,
      engine: engine,
      api: _withoutArabicSubtitles(),
      width: 844,
      height: 390,
    );
    await openMovie(tester);
    final note = find.text('No Arabic subtitles. Available: English');
    expect(note, findsNothing, reason: 'not over the loader');
    engine.emitReady();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(note, findsOneWidget);
    // Beside Skip intro, which this film has from its first second.
    final box = find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first;
    final skip = find.widgetWithText(OutlinedButton, 'Skip intro');
    expect(
      tester.getRect(box).overlaps(tester.getRect(skip)),
      isFalse,
      reason: '${tester.getRect(box)} ${tester.getRect(skip)}',
    );
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(note, findsNothing);
  });

  testWidgets('in Arabic, the note is beside Skip intro too', (tester) async {
    final engine = FakeEngine();
    await pumpApp(
      tester,
      engine: engine,
      api: _withoutArabicSubtitles(),
      store: MemoryPreferenceStore({PreferenceKeys.language: 'ar'}),
      width: 844,
      height: 390,
    );
    await openMovie(tester, play: 'تشغيل');
    engine.emitReady();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final note = tester.getRect(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );
    final skip = tester.getRect(
      find.widgetWithText(OutlinedButton, 'تخطَّ المقدمة'),
    );
    expect(skip.center.dx, lessThan(422), reason: 'at the end side: $skip');
    expect(note.left, greaterThanOrEqualTo(skip.right), reason: '$note $skip');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  // A phone on its side, a taller one with bigger text, a tablet.
  for (final (width, height, textScale) in [
    (804.0, 360.0, 1.0),
    (844.0, 390.0, 1.3),
    (1280.0, 800.0, 1.0),
  ]) {
    testWidgets('with the controls up, subtitles are between the seek bar and '
        'the play button at $width × $height, text × $textScale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final engine = FakeEngine();
      await pumpApp(tester, engine: engine, width: width, height: height);
      await openMovie(tester);
      engine
        ..emitReady()
        ..emitSubtitleText(['One line', 'and a second']);
      await tester.pump();
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(SubtitleLayer)),
      ).read(settingsProvider.notifier);
      await settings.setSubtitleBackground(SubtitleBackground.box);
      for (final position in SubtitlePosition.values) {
        for (final size in [SubtitleSize.medium, SubtitleSize.large]) {
          await settings.setSubtitlePosition(position);
          await settings.setSubtitleSize(size);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          final lines = tester.getRect(
            find.descendant(
              of: find.byType(SubtitleLayer),
              matching: find.byType(DecoratedBox),
            ),
          );
          final play = tester.getRect(find.byTooltip('Pause'));
          final seek = tester.getRect(find.byType(SeekBar));
          final reason = '$position $size: $play $lines $seek';
          expect(lines.top, greaterThanOrEqualTo(play.bottom), reason: reason);
          expect(lines.bottom, lessThanOrEqualTo(seek.top), reason: reason);
        }
      }
    });
  }

  testWidgets('the fit chip cycles with a short note', (tester) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady();
    await tester.pump();

    await tester.tap(find.byTooltip('Screen fit'));
    await tester.pump();
    expect(find.text('Fill'), findsOneWidget);
    expect(find.byIcon(Icons.crop_free), findsWidgets);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Fill'), findsNothing);

    await tester.tap(find.byTooltip('Screen fit'));
    await tester.pump();
    expect(find.text('Stretch'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('below 480 dp the chips fold into one menu', (tester) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 460, height: 300);
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(routerProvider)
        .push('/watch/3119279');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    engine.emitReady();
    await tester.pump();

    expect(find.text('1080p'), findsNothing);
    await tester.tap(find.byTooltip('More options'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Below 600 dp menus are bottom sheets.
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('1080p'), findsOneWidget);

    await tester.tap(find.text('Speed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text(speedLabel(1.5)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(engine.rate, 1.5);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('a title without streams says so, with Back', (tester) async {
    await pumpApp(
      tester,
      width: 844,
      height: 390,
      api: fixtureApi([FakeApiClient.path('transcoddedFiles/', <Object?>[])]),
    );
    await openMovie(tester);
    expect(find.text("This video isn't available right now."), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Back'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerScreen), findsNothing);
  });

  testWidgets('an undecodable quality drops one step, with a note', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady(at: const Duration(minutes: 5));
    await tester.pump();
    engine.emitError('decoder: MediaCodecVideoRenderer error');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.opened, hasLength(2));
    expect(engine.opened.last.start, const Duration(minutes: 5));
    expect(
      find.text("This device couldn't play 1080p, so it switched to 720p."),
      findsOneWidget,
    );
  });

  testWidgets('a quality that keeps failing drops one step, with a note', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    // Its retries, then one more failure.
    for (var i = 0; i <= PlayerController.retriesBeforeLowering; i++) {
      engine.emitError('Failed to open https://cdn/x.mp4.');
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
    }
    expect(engine.opened.last.source.uri, contains('/60FABD45-')); // 720p
    expect(
      engine.opened,
      hasLength(2 + PlayerController.retriesBeforeLowering),
    );
    expect(
      find.text("1080p wouldn't load, so it switched to 720p."),
      findsOneWidget,
    );
  });

  for (final (name, size, scale) in [
    ('a phone held sideways', const Size(844, 390), 1.0),
    ('a tablet', const Size(1280, 800), 1.0),
    ('a phone at 2x text', const Size(915, 412), 2.0),
  ]) {
    testWidgets('a note sits above the seek bar: $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final engine = FakeEngine();
      await pumpApp(
        tester,
        engine: engine,
        width: size.width,
        height: size.height,
      );
      // Straight in the player: at 2x text the title page's Play is below
      // a sideways phone's screen.
      ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
          .read(routerProvider)
          .push(
            '/watch/3119279',
            extra: const PlaybackRequest(
              item: MediaItem(
                id: '3119279',
                title: LocalizedText(en: 'Movie'),
                kind: VideoKind.movies,
              ),
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      engine.emitReady(at: const Duration(minutes: 5));
      await tester.pump();
      engine.emitError('decoder: MediaCodecVideoRenderer error');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final note = find.byType(SnackBar);
      expect(note, findsOneWidget);
      // The controls are up while it opens the lower quality.
      final bar = find.byType(SeekBar);
      expect(bar, findsOneWidget);
      // The note's own box, inside the margin around it.
      final noteBottom = tester
          .getRect(
            find.descendant(of: note, matching: find.byType(Material)).first,
          )
          .bottom;
      final barTop = tester
          .getRect(find.ancestor(of: bar, matching: find.byType(Row)).first)
          .top;
      expect(noteBottom, lessThanOrEqualTo(barTop), reason: name);
    });
  }

  testWidgets('a note waits for "Resuming from", then takes its place', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(
      tester,
      engine: engine,
      width: 844,
      height: 390,
      library: MemoryLibraryRepository([
        WatchProgress(
          videoId: '3119279',
          position: const Duration(minutes: 14),
          duration: const Duration(minutes: 100),
          updatedAt: DateTime(2026, 12, 8),
          title: const LocalizedText(en: 'Movie'),
        ),
      ]),
    );
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(routerProvider)
        .push(
          '/watch/3119279',
          extra: const PlaybackRequest(
            item: MediaItem(
              id: '3119279',
              title: LocalizedText(en: 'Movie'),
              kind: VideoKind.movies,
            ),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    engine.emitReady(at: const Duration(minutes: 14, seconds: 1));
    await tester.pump();
    engine.emitError('decoder: MediaCodecVideoRenderer error');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    engine.emitReady(at: const Duration(minutes: 14, seconds: 2));
    await tester.pump();
    final pill = find.ancestor(
      of: find.textContaining('Resuming from'),
      matching: find.byType(DecoratedBox),
    );
    expect(pill, findsWidgets);
    final pillBottom = tester.getRect(pill.first).bottom;
    final barTop = tester
        .getRect(
          find
              .ancestor(of: find.byType(SeekBar), matching: find.byType(Row))
              .first,
        )
        .top;
    expect(pillBottom, lessThanOrEqualTo(barTop));
    // They'd share the place above the seek bar: the note waits.
    expect(find.byType(SnackBar), findsNothing);

    // "Resuming from" goes 5 s after playback starts; then the note.
    for (var i = 0; i < 6; i++) {
      engine.emitPosition(Duration(minutes: 14, seconds: 3 + i));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('Resuming from'), findsNothing);
    final note = find.byType(SnackBar);
    expect(note, findsOneWidget);
    expect(
      find.text("This device couldn't play 1080p, so it switched to 720p."),
      findsOneWidget,
    );
    final noteBottom = tester
        .getRect(
          find.descendant(of: note, matching: find.byType(Material)).first,
        )
        .bottom;
    expect(noteBottom, lessThanOrEqualTo(barTop));
  });

  testWidgets('in Arabic the top bar flips but the seek bar stays LTR', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(
      tester,
      engine: engine,
      width: 844,
      height: 390,
      store: MemoryPreferenceStore({PreferenceKeys.language: 'ar'}),
    );
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(routerProvider)
        .push('/home/title/3119279');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    engine.emitReady();
    await tester.pump();

    expect(directionAt(tester, find.byType(PlayerScreen)), TextDirection.rtl);
    final bar = find.byType(SeekBar);
    expect(
      Directionality.of(
        tester.element(
          find.descendant(of: bar, matching: find.byType(CustomPaint)),
        ),
      ),
      TextDirection.ltr,
    );
    // Back sits at the start edge: the right side in RTL.
    final back = tester.getCenter(find.byIcon(Icons.arrow_back));
    expect(back.dx, greaterThan(844 / 2));
  });
  testWidgets('Up next shows near the end; Play now and Hide', (tester) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openEpisode(tester);
    engine.emitReady(
      duration: const Duration(minutes: 22),
      at: const Duration(minutes: 10),
    );
    await tester.pump();
    expect(find.byType(UpNextCard), findsNothing);
    expect(find.text('Season 2 · Episode 1'), findsOneWidget);

    engine.emitPosition(const Duration(minutes: 20, seconds: 30));
    await tester.pump();
    expect(find.text('Up next'), findsOneWidget);
    expect(find.text('Season 3 · Episode 1'), findsOneWidget);
    // It stays when the controls hide.
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(UpNextCard), findsOneWidget);

    await tester.tap(find.text('Hide'));
    await tester.pump();
    expect(find.byType(UpNextCard), findsNothing);

    await tester.tap(find.byType(PlayerScreen), warnIfMissed: false);
    await tester.pump();
    await tester.tap(find.text('Next episode'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(engine.opened, hasLength(2));
    engine.emitReady(duration: const Duration(minutes: 22));
    await tester.pump();
    expect(find.text('Season 3 · Episode 1'), findsOneWidget);
  });

  testWidgets('the Episodes panel switches episode in place', (tester) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openEpisode(tester);
    engine.emitReady(duration: const Duration(minutes: 22));
    engine.pause();
    await tester.pump();

    await tester.tap(find.text('Episodes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // A side panel at the end edge, from 600 dp.
    expect(find.byType(BottomSheet), findsNothing);
    final panel = tester.getRect(find.byType(EpisodeList));
    expect(panel.right, closeTo(844, 1));
    expect(panel.left, greaterThan(844 / 2));

    await tester.ensureVisible(find.text('Season 5'));
    await tester.pump();
    await tester.tap(find.text('Season 5'));
    await tester.pump();
    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(EpisodeList), findsNothing);
    expect(engine.opened, hasLength(2));
    expect(engine.opened.last.play, isTrue);
    engine.emitReady(duration: const Duration(minutes: 22));
    await tester.pump();
    expect(find.text('Season 5 · Episode 1'), findsOneWidget);
  });

  testWidgets('the Episodes sheet of a narrow window opens on the episode '
      'playing', (tester) async {
    await pumpApp(
      tester,
      api: fixtureApi([
        FakeApiClient.path('videoSeason/', madeUpEpisodes(20, 26)),
      ]),
    );
    showEpisodesPanel(
      tester.element(find.byType(FloatingTabBar)),
      seriesId: '4328',
      current: Episode(id: '15021', season: 15, episode: 21),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Episode 21').hitTestable(), findsOneWidget);
  });

  // A phone and a desktop window: a side panel.
  for (final (width, height) in [(844.0, 390.0), (1280.0, 800.0)]) {
    testWidgets('the Episodes panel opens on the episode playing '
        '(${width.toInt()} × ${height.toInt()})', (tester) async {
      Future<Rect> open(String id) async {
        final engine = FakeEngine();
        await tester.pumpWidget(const SizedBox());
        await pumpApp(
          tester,
          engine: engine,
          api: fixtureApi([
            FakeApiClient.path('videoSeason/', madeUpEpisodes(20, 26)),
          ]),
          width: width,
          height: height,
        );
        await openEpisode(tester, id: id);
        engine.emitReady(duration: const Duration(minutes: 22));
        engine.pause();
        await tester.pump();
        await tester.tap(find.text('Episodes'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final row = find.byWidgetPredicate((w) => w is EpisodeRow && w.current);
        expect(row.hitTestable(), findsOneWidget);
        return tester.getRect(row);
      }

      final row = await open('15021');
      expect(find.text('Episode 21').hitTestable(), findsOneWidget);
      // With episodes on both sides of it.
      expect(row.top, greaterThan(row.height));
      expect(row.bottom, lessThan(height - row.height));
      // Its season is in view among the chips, once they are.
      Scrollable.of(tester.element(find.byType(EpisodeList))).position
          .jumpTo(0);
      await tester.pump();
      expect(find.text('Season 15').hitTestable(), findsOneWidget);

      // The first is already in view: the season chips stay too.
      await open('1001');
      expect(find.text('Season 1').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('Skip intro: up by itself for 8 s, then with the controls', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    // The fixture movie's intro runs 0–27.1 s.
    engine.emitReady(at: const Duration(seconds: 2));
    await tester.pump();
    final skip = find.byType(SkipIntroButton);
    bool shown() => tester.widget<SkipIntroButton>(skip).visible;
    expect(find.text('Skip intro'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    expect(tester.widget<AnimatedOpacity>(controlsFade).opacity, 0);
    expect(shown(), isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect(shown(), isFalse);

    await tester.tapAt(const Offset(422, 195));
    await tester.pump();
    expect(shown(), isTrue);
    await tester.tap(find.text('Skip intro'));
    await tester.pump();
    expect(engine.seeks.last, const Duration(milliseconds: 27121));
    expect(skip, findsNothing);
  });

  testWidgets('dragging the seek bar shows the frame and the time', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(
      tester,
      engine: engine,
      width: 844,
      height: 390,
      api: fixtureApi([
        FakeApiClient.fixtureAt('video_thumbnails/', 'thumbnails'),
      ]),
    );
    await openMovie(tester);
    engine.emitReady(
      duration: const Duration(hours: 1),
      at: const Duration(minutes: 1),
    );
    engine.emitAspectRatio(1.9);
    await tester.pump();

    final bar = tester.getRect(find.byType(SeekBar));
    final drag = await tester.startGesture(
      bar.centerLeft + const Offset(20, 0),
    );
    await tester.pump();
    await drag.moveTo(bar.center);
    await tester.pump();
    // 6 sheets of 100 frames, one every 10 s: frames up to 100 min.
    expect(find.byType(SeekPreviewFrame), findsOneWidget);
    // Drawn at the video's shape, not the 16:9 cell's; 90 dp tall on a
    // phone, larger in a wide window.
    expect(tester.getSize(find.byType(SeekPreviewFrame)), const Size(171, 90));
    expect(SeekPreviewFrame.heightFor(1600), 144);
    expect(SeekPreviewFrame.heightFor(3000), 150);
    expect(find.text('30:00'), findsOneWidget);
    await drag.up();
    await tester.pump();
    expect(find.byType(SeekPreviewFrame), findsNothing);
    expect(engine.seeks.last, const Duration(minutes: 30));
  });

  testWidgets('without previews the seek bar shows the time alone', (
    tester,
  ) async {
    final engine = FakeEngine();
    await pumpApp(tester, engine: engine, width: 844, height: 390);
    await openMovie(tester);
    engine.emitReady(duration: const Duration(hours: 1));
    await tester.pump();

    final bar = tester.getRect(find.byType(SeekBar));
    final drag = await tester.startGesture(
      bar.centerLeft + const Offset(20, 0),
    );
    await tester.pump();
    await drag.moveTo(bar.center);
    await tester.pump();
    expect(find.byType(SeekPreviewFrame), findsNothing);
    expect(find.text('30:00'), findsOneWidget);
    // A finger is on the thumb: the time sits well above it.
    expect(tester.getRect(find.text('30:00')).bottom, lessThan(bar.top - 20));
    await drag.up();
  });
  group('phone gestures (PLAYER.md §9.1)', () {
    Future<FakeEngine> playing(
      WidgetTester tester, {
      MemoryPreferenceStore? store,
    }) async {
      final engine = FakeEngine();
      await pumpApp(
        tester,
        store: store,
        engine: engine,
        width: 844,
        height: 390,
      );
      await openMovie(tester);
      engine.emitReady(
        duration: const Duration(hours: 2),
        at: const Duration(minutes: 10),
      );
      await tester.pump();
      // Let the controls hide.
      await tester.pump(const Duration(seconds: 4));
      return engine;
    }

    double opacity(WidgetTester tester) =>
        tester.widget<AnimatedOpacity>(controlsFade).opacity;

    testWidgets('double taps on a side seek, and more taps add up', (
      tester,
    ) async {
      final engine = await playing(tester);
      const right = Offset(760, 150);
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(right);
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Two taps make a double tap (+10 s), the third adds 10 s more.
      expect(engine.seeks, [
        const Duration(minutes: 10, seconds: 10),
        const Duration(minutes: 10, seconds: 20),
      ]);
      expect(find.text('\u2066+20\u2069 s'), findsOneWidget);
      await tester.pump(GestureLayer.streakWindow);
      // The controls stayed hidden.
      expect(opacity(tester), 0);

      // The left side goes back, in Arabic too (physical sides).
      await tester.tapAt(const Offset(80, 150));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(80, 150));
      await tester.pump(GestureLayer.streakWindow);
      expect(engine.seeks.last, const Duration(minutes: 10, seconds: 10));
    });

    testWidgets('double taps skip as far as Settings says, the buttons 10 s', (
      tester,
    ) async {
      final engine = await playing(
        tester,
        store: MemoryPreferenceStore({
          PreferenceKeys.language: 'en',
          PreferenceKeys.skipStep: 30,
        }),
      );
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(const Offset(760, 150));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(engine.seeks, [
        const Duration(minutes: 10, seconds: 30),
        const Duration(minutes: 11),
      ]);
      expect(find.text('\u2066+60\u2069 s'), findsOneWidget);
      await tester.pump(GestureLayer.streakWindow);

      for (var i = 0; i < 2; i++) {
        await tester.tapAt(const Offset(80, 150));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(engine.seeks.last, const Duration(minutes: 10, seconds: 30));
      await tester.pump(GestureLayer.streakWindow);

      // The middle shows the controls.
      await tester.tapAt(const Offset(422, 80));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.forward_10));
      await tester.pump();
      expect(engine.seeks.last, const Duration(minutes: 10, seconds: 40));
    });

    testWidgets('swipes: up and down set brightness, sideways does nothing', (
      tester,
    ) async {
      final engine = await playing(tester);
      final brightness = find.byIcon(Icons.brightness_6_outlined);

      /// Swipes, checks the level mid-swipe, then lifts the finger.
      Future<void> swipe(Offset from, Offset by, Matcher level) async {
        final g = await tester.startGesture(from);
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await g.moveBy(by / 4);
          await tester.pump();
        }
        expect(brightness, level);
        await g.up();
        await tester.pump(const Duration(seconds: 1));
      }

      // Sideways: no seek, no level.
      await swipe(const Offset(300, 150), const Offset(200, 0), findsNothing);
      expect(engine.seeks, isEmpty);

      // From the screen edge: left to the system.
      await swipe(const Offset(10, 300), const Offset(0, -150), findsNothing);

      // The left half: brightness.
      await swipe(
        const Offset(200, 300),
        const Offset(0, -150),
        findsOneWidget,
      );
    });

    testWidgets('a volume swipe starts from the volume of that moment', (
      tester,
    ) async {
      const channel = MethodChannel('io.github.sharon_xa.cinemakom/platform');
      var volume = 0.0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'mediaVolume':
            return volume;
          case 'setMediaVolume':
            volume = (call.arguments as Map)['level'] as double;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await playing(tester);

      // Headphones with a volume of their own, or the volume keys.
      volume = 0.5;
      final g = await tester.startGesture(const Offset(644, 300));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, -15));
        await tester.pump();
      }
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      expect(volume, inExclusiveRange(0.5, 0.8));
    });

    testWidgets('a pinch does nothing (no pinch to fill)', (tester) async {
      await playing(tester);
      Future<void> pinch(double from, double to) async {
        final a = await tester.startGesture(Offset(422 - from, 195));
        final b = await tester.startGesture(Offset(422 + from, 195));
        await tester.pump();
        await a.moveTo(Offset(422 - to, 195));
        await b.moveTo(Offset(422 + to, 195));
        await tester.pump();
        await a.up();
        await b.up();
        await tester.pump();
      }

      await pinch(60, 160);
      expect(find.text('Fill'), findsNothing);
      await pinch(160, 60);
      expect(find.text('Fit'), findsNothing);
    });

    testWidgets('the lock ignores touches until Unlock', (tester) async {
      final engine = await playing(tester);
      await tester.tapAt(const Offset(422, 195));
      await tester.pump();
      await tester.tap(find.byTooltip('Lock controls'));
      await tester.pump();
      expect(opacity(tester), 0);
      expect(find.text('Unlock'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Unlock'), findsNothing);

      // Taps only bring back Unlock; double taps and swipes do nothing.
      await tester.tapAt(const Offset(760, 150));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(760, 150));
      await tester.pump(GestureLayer.streakWindow);
      expect(engine.seeks, isEmpty);
      expect(opacity(tester), 0);
      expect(find.text('Unlock'), findsOneWidget);

      // Back unlocks instead of leaving.
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(find.text('Unlock'), findsNothing);
      expect(opacity(tester), 1);
    });
  });
  group('desktop keys and mouse (PLAYER.md §9.2)', () {
    /// A movie playing at 10:00 of 2 h, on a 1280×720 Linux window.
    Future<(FakeEngine, FakeFullScreen)> desktop(
      WidgetTester tester, {
      MemoryPreferenceStore? store,
    }) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final engine = FakeEngine();
      final window = FakeFullScreen();
      await pumpApp(
        tester,
        store: store,
        engine: engine,
        fullScreen: window,
        width: 1280,
        height: 720,
      );
      await openMovie(tester);
      engine.emitReady(
        duration: const Duration(hours: 2),
        at: const Duration(minutes: 10),
      );
      await tester.pump();
      return (engine, window);
    }

    Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump();
    }

    testWidgets('keys: play, seek, volume, mute, speed, tenths', (
      tester,
    ) async {
      final (engine, _) = await desktop(tester);
      try {
        await key(tester, LogicalKeyboardKey.keyK);
        expect(engine.isPlaying, isFalse);
        await key(tester, LogicalKeyboardKey.space);
        expect(engine.isPlaying, isTrue);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await key(tester, LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(engine.seeks.last, const Duration(minutes: 11));

        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(engine.volume, 95);
        expect(find.text('95%'), findsOneWidget);
        await key(tester, LogicalKeyboardKey.keyM);
        expect(engine.volume, 0);
        expect(find.text('Muted'), findsOneWidget);

        await key(tester, LogicalKeyboardKey.bracketRight);
        expect(engine.rate, 1.25);
        await key(tester, LogicalKeyboardKey.bracketLeft);
        await key(tester, LogicalKeyboardKey.bracketLeft);
        expect(engine.rate, 0.75);

        await key(tester, LogicalKeyboardKey.keyH);
        await key(tester, LogicalKeyboardKey.keyH);
        expect(engine.subtitleDelay, const Duration(milliseconds: 200));
        expect(find.text('+0.2 s'), findsOneWidget);
        for (var i = 0; i < 3; i++) {
          await key(tester, LogicalKeyboardKey.keyG);
        }
        expect(engine.subtitleDelay, const Duration(milliseconds: -100));

        await key(tester, LogicalKeyboardKey.digit5);
        expect(engine.seeks.last, const Duration(hours: 1));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('the arrows skip as far as Settings says, Shift 60 s', (
      tester,
    ) async {
      final (engine, _) = await desktop(
        tester,
        store: MemoryPreferenceStore({
          PreferenceKeys.language: 'en',
          PreferenceKeys.skipStep: 30,
        }),
      );
      try {
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(engine.seeks.last, const Duration(minutes: 10, seconds: 30));
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(engine.seeks.last, const Duration(minutes: 10));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await key(tester, LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(engine.seeks.last, const Duration(minutes: 11));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('a click plays or pauses, a double click goes full screen', (
      tester,
    ) async {
      final (engine, window) = await desktop(tester);
      try {
        await tester.tapAt(const Offset(300, 200));
        await tester.pump(const Duration(milliseconds: 500));
        expect(engine.isPlaying, isFalse);
        expect(window.isOn, isFalse);

        await tester.tapAt(const Offset(300, 200));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(const Offset(300, 200));
        await tester.pump(const Duration(milliseconds: 500));
        // Two clicks: paused, then playing again, and full screen.
        expect(engine.isPlaying, isFalse);
        expect(window.isOn, isTrue);
        expect(find.byTooltip('Exit full screen'), findsOneWidget);

        // Esc leaves full screen first, then the player.
        await key(tester, LogicalKeyboardKey.escape);
        expect(window.isOn, isFalse);
        expect(find.byType(PlayerScreen), findsOneWidget);
        await key(tester, LogicalKeyboardKey.keyF);
        expect(window.isOn, isTrue);
        // Leaving the player gives the window back.
        await key(tester, LogicalKeyboardKey.escape);
        await key(tester, LogicalKeyboardKey.escape);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(PlayerScreen), findsNothing);
        expect(window.isOn, isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('Esc closes a menu first, in a window too', (tester) async {
      final (_, window) = await desktop(tester);
      try {
        for (final full in [false, true]) {
          if (full) await key(tester, LogicalKeyboardKey.keyF);
          expect(window.isOn, full);
          await tester.tap(find.text(speedLabel(1)));
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(speedLabel(1.5)), findsOneWidget);
          await key(tester, LogicalKeyboardKey.escape);
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(speedLabel(1.5)), findsNothing);
          expect(find.byType(PlayerScreen), findsOneWidget);
          expect(window.isOn, full);
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('the scroll wheel sets the volume', (tester) async {
      final (engine, _) = await desktop(tester);
      try {
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.hover(const Offset(300, 200)));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 50)));
        await tester.pump();
        expect(engine.volume, 95);
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -50)));
        await tester.pump();
        expect(engine.volume, 100);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('shortcuts still work under an Arabic keyboard layout', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final engine = FakeEngine();
      final window = FakeFullScreen();
      try {
        await pumpApp(
          tester,
          engine: engine,
          fullScreen: window,
          width: 1280,
          height: 688,
          devicePixelRatio: 1.5,
          store: MemoryPreferenceStore({PreferenceKeys.language: 'ar'}),
        );
        ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
            .read(routerProvider)
            .push('/watch/3119279');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        engine.emitReady(
          duration: const Duration(hours: 2),
          at: const Duration(minutes: 10),
        );
        await tester.pump();

        Future<void> pressArabic(
          PhysicalKeyboardKey physical,
          int codePoint,
        ) async {
          final logical = LogicalKeyboardKey(codePoint);
          final down = KeyDownEvent(
            physicalKey: physical,
            logicalKey: logical,
            character: String.fromCharCode(codePoint),
            timeStamp: Duration.zero,
          );
          final up = KeyUpEvent(
            physicalKey: physical,
            logicalKey: logical,
            timeStamp: const Duration(milliseconds: 10),
          );
          HardwareKeyboard.instance.handleKeyEvent(down);
          // ignore: deprecated_member_use
          ServicesBinding.instance.keyEventManager.keyMessageHandler?.call(
            // ignore: deprecated_member_use
            KeyMessage([down], null),
          );
          HardwareKeyboard.instance.handleKeyEvent(up);
          // ignore: deprecated_member_use
          ServicesBinding.instance.keyEventManager.keyMessageHandler?.call(
            // ignore: deprecated_member_use
            KeyMessage([up], null),
          );
          await tester.pump();
        }

        // Physical K -> Arabic ن (U+0646): pause.
        await pressArabic(PhysicalKeyboardKey.keyK, 0x0646);
        expect(engine.isPlaying, isFalse);
        // Physical F -> Arabic ب (U+0628): fullscreen.
        await pressArabic(PhysicalKeyboardKey.keyF, 0x0628);
        expect(window.isOn, isTrue);
        // Physical M -> Arabic ة (U+0629): mute.
        await pressArabic(PhysicalKeyboardKey.keyM, 0x0629);
        expect(engine.volume, 0);
        // Physical ] -> Arabic د (U+062F): faster.
        await pressArabic(PhysicalKeyboardKey.bracketRight, 0x062F);
        expect(engine.rate, 1.25);
        // Physical [ -> Arabic ج (U+062C): slower.
        await pressArabic(PhysicalKeyboardKey.bracketLeft, 0x062C);
        expect(engine.rate, 1.0);
        // Physical H -> Arabic ا (U+0627): subtitles later.
        await pressArabic(PhysicalKeyboardKey.keyH, 0x0627);
        expect(engine.subtitleDelay, const Duration(milliseconds: 100));
        // Physical 5 -> Arabic-Indic ٥ (U+0665): jump to 50%.
        await pressArabic(PhysicalKeyboardKey.digit5, 0x0665);
        expect(engine.seeks.last, const Duration(hours: 1));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
