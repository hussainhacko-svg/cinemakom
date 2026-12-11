// Tab on every screen (docs/DESKTOP.md K4): the top bar, then the page
// from the top, along the reading direction, every stop in sight, and
// round to the bar at the end.

import 'dart:io';

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/shell/top_bar.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_harness.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

final _dir = Directory.systemTemp.createTempSync('k4-dl').path;

Download _download(String id) {
  File('$_dir/$id.mp4').writeAsBytesSync(const [0]);
  return Download(
    videoId: id,
    titleId: id,
    title: LocalizedText(en: 'Title $id'),
    kind: VideoKind.movies,
    quality: '1080p',
    baseDirectory: 'root',
    directory: _dir,
    fileName: '$id.mp4',
    status: DownloadStatus.complete,
    totalBytes: 1024 * 1024 * 1024,
    addedAt: DateTime(2026, 11, 19),
  );
}

bool _inBar() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<TopBar>() !=
    null;

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pumpAndSettle();
}

/// Tabs from the bar's first stop round to it again, checking each stop
/// in the page; how many stops the page had.
Future<int> _walk(
  WidgetTester tester,
  String screen, {
  required bool rtl,
}) async {
  for (var i = 0; i < 5; i++) {
    await _tab(tester);
    expect(_inBar(), isTrue, reason: '$screen: bar stop $i');
  }
  var stops = 0;
  double? lastY;
  double? lastX;
  double? lastTop;
  ScrollableState? lastPage;
  while (true) {
    await _tab(tester);
    final focus = FocusManager.instance.primaryFocus!;
    if (_inBar()) break;
    stops++;
    expect(stops, lessThan(400), reason: "$screen never comes round");
    final where = '$screen, stop $stops (${focus.debugLabel})';
    expect(focus, isNot(isA<FocusScopeNode>()), reason: '$where: nothing');
    final c = focus.context!;
    final box = c.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    // In sight: the focus scrolls the page and the rows to it.
    expect(rect.top, greaterThanOrEqualTo(-0.5), reason: where);
    expect(rect.bottom, lessThanOrEqualTo(800.5), reason: where);
    expect(rect.left, greaterThanOrEqualTo(-0.5), reason: where);
    expect(rect.right, lessThanOrEqualTo(1280.5), reason: where);
    // Down the page: where it sits in the page, scrolled or not, from the
    // page's own top (the top bar sliding away moves the page up).
    final page = Scrollable.maybeOf(c, axis: Axis.vertical);
    final pageTop = page == null
        ? 0.0
        : (page.context.findRenderObject()! as RenderBox)
              .localToGlobal(Offset.zero)
              .dy;
    final y = rect.top - pageTop + (page?.position.pixels ?? 0);
    final x = rtl ? -rect.right : rect.left;
    if (lastY != null && page != lastPage) {
      // Into or out of the page's scroll view (the back button above it,
      // then the poster at its top): compared on the window.
      expect(rect.top, greaterThan(lastTop!), reason: '$where: back up');
    } else if (lastY != null) {
      // Side by side (a row, or Play beside Favorite) or further down.
      final sameLine = (y - lastY).abs() <= 16;
      if (sameLine) {
        expect(x, greaterThan(lastX!), reason: '$where: backwards in a line');
      } else {
        expect(y, greaterThan(lastY), reason: '$where: back up the page');
      }
    }
    lastY = y;
    lastX = x;
    lastTop = rect.top;
    lastPage = page;
  }
  return stops;
}

Future<void> _open(WidgetTester tester, String location) async {
  final router = ProviderScope.containerOf(
    tester.element(find.byType(CinemakomApp)),
  ).read(routerProvider);
  if (location.split('/').length > 2) {
    router.push(location);
  } else {
    router.go(location);
  }
  await tester.pumpAndSettle();
}

void main() {
  const screens = {
    '/home': 10,
    '/search': 10,
    '/library': 2,
    '/downloads': 2,
    '/settings': 8,
    '/home/title/3119279': 10,
    '/home/title/4328': 10,
    '/home/genre/1': 5,
    '/home/person/1': 2,
  };
  for (final language in ['en', 'ar']) {
    for (final MapEntry(key: location, value: atLeast) in screens.entries) {
      testWidgets('$location ($language)', (tester) async {
        await pumpApp(
          tester,
          store: MemoryPreferenceStore({PreferenceKeys.language: language}),
          downloads: MemoryDownloadStore([_download('a'), _download('b')]),
          width: 1280,
          height: 800,
          devicePixelRatio: 1,
        );
        await _open(tester, location);
        final stops = await _walk(tester, location, rtl: language == 'ar');
        expect(stops, greaterThanOrEqualTo(atLeast));
      }, variant: _desktop);
    }
  }

  testWidgets('an empty page: round the bar, no stop on the page itself', (
    tester,
  ) async {
    await pumpApp(tester, width: 1280, height: 800, devicePixelRatio: 1);
    await _open(tester, '/downloads');
    expect(await _walk(tester, 'Downloads (empty)', rtl: false), 0);
    // And back the other way: the first tab, then the last.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(_inBar(), isTrue);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<Semantics>()
          ?.properties
          .label,
      startsWith('Settings'),
    );
  }, variant: _desktop);
}
