// The title page's poster opens full size, to zoom or save (DESIGN.md §8
// Details): the gallery on a phone, a save dialog on a computer.

import 'dart:io';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/widgets/pressable.dart';
import 'package:cinemakom/features/details/widgets/poster_viewer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/app_harness.dart';
import '../helpers/fake_downloader.dart';
import '../helpers/fake_poster_files.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

Future<void> _openTitle(WidgetTester tester) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push('/home/title/3119279');
  await tester.pumpAndSettle();
}

Future<void> _openPoster(WidgetTester tester) async {
  await tester.tap(
    find.byWidgetPredicate(
      (w) => w is Pressable && w.label == 'Open the poster',
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(PosterViewer), findsOneWidget);
}

/// Taps Save and lets its file work (real files) finish.
Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text('Save poster'));
  for (var i = 0; i < 50; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Save poster'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    if (button.onPressed != null) return;
  }
  fail('saving never finished');
}

void main() {
  test('the file type comes from the URL', () {
    expect(posterType('https://h/a_poster.png').extension, 'png');
    expect(posterType('https://h/a_poster.webp').mimeType, 'image/webp');
    expect(posterType('https://h/a_poster.jfif').extension, 'jpg');
    expect(posterType('https://h/a_poster.JPEG?x=1').mimeType, 'image/jpeg');
  });

  testWidgets('a phone: the poster opens full size and Save puts it in '
      'the gallery', (tester) async {
    final downloader = FakeDownloader();
    final posters = FakePosterFiles();
    await pumpApp(tester, downloader: downloader, posterFiles: posters);
    await _openTitle(tester);
    await _openPoster(tester);
    final viewer = tester.widget<PosterViewer>(find.byType(PosterViewer));
    // The original upload, not the card's 293 px thumbnail.
    expect(viewer.url, isNot(contains('_thumb')));

    await _save(tester);
    expect(posters.asked, [viewer.url]);
    expect(downloader.gallery, hasLength(1));
    expect(
      p.basename(downloader.gallery.single),
      '${viewer.title} poster${p.extension(viewer.url).replaceAll('jpeg', 'jpg')}',
    );
    expect(find.textContaining('Saved to Pictures/Cinemakom'), findsOneWidget);

    // Back closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PosterViewer), findsNothing);
  });

  testWidgets('a computer: Save asks where, and Esc closes it', (tester) async {
    final posters = FakePosterFiles();
    final to = p.join(posters.dir.path, 'Pictures', 'mine.jpg');
    Directory(p.dirname(to)).createSync();
    posters.saveTo = to;
    await pumpApp(
      tester,
      posterFiles: posters,
      width: 1920,
      height: 1080,
      devicePixelRatio: 1,
    );
    await _openTitle(tester);
    await _openPoster(tester);
    final viewer = tester.widget<PosterViewer>(find.byType(PosterViewer));

    await _save(tester);
    expect(posters.suggested.single, startsWith('${viewer.title} poster.'));
    expect(File(to).readAsBytesSync(), [1, 2, 3]);
    expect(find.textContaining(p.dirname(to)), findsOneWidget);

    // Cancelled: nothing is said.
    posters.saveTo = null;
    await _save(tester);
    expect(find.byKey(const ValueKey('poster-message')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PosterViewer), findsNothing);
  }, variant: _desktop);

  testWidgets('the labelled Close button closes it', (tester) async {
    await pumpApp(tester, width: 1920, height: 1080, devicePixelRatio: 1);
    await _openTitle(tester);
    await _openPoster(tester);
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PosterViewer), findsNothing);
  }, variant: _desktop);
}
