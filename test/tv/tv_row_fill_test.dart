import 'package:cinemakom/app/l10n/app_localizations.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/tv/focus/tv_screen.dart';
import 'package:cinemakom/tv/theme/tv_space.dart';
import 'package:cinemakom/tv/theme/tv_text.dart';
import 'package:cinemakom/tv/tv_keys.dart';
import 'package:cinemakom/tv/widgets/tv_poster_card.dart';
import 'package:cinemakom/tv/widgets/tv_row.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'tv_driver.dart';

// A row that comes in while Home moves gets its cards over a few frames
// (docs/OPTIMIZATION.md Z6), and focus never notices.

const _rows = 14;

List<MediaItem> _items(int row) => [
  for (var i = 0; i < 20; i++)
    MediaItem(
      id: '$row-$i',
      title: LocalizedText(en: 'R$row C$i'),
      kind: VideoKind.movies,
    ),
];

Finder _row(int row) => find.byWidgetPredicate(
  (w) => w is TvPosterRow && w.order == row,
  skipOffstage: false,
);

int _cards(int row) => find
    .descendant(
      of: _row(row),
      matching: find.byType(TvPosterCard, skipOffstage: false),
      skipOffstage: false,
    )
    .evaluate()
    .length;

/// A page of rows as Home has them.
Future<TvDriver> _pump(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(1920, 1080)
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildMarqueeTvTheme(arabic: false),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        shortcuts: tvShortcuts,
        home: Scaffold(
          body: TvScreen(
            keylineTop: TvSpace.homeRowKeyline,
            builder: (context, scroll) => ListView.builder(
              controller: scroll,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              itemCount: _rows,
              itemBuilder: (_, i) => TvPosterRow(
                order: i,
                initial: i == 0,
                title: 'ROW $i',
                items: _items(i),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return TvDriver(tester);
}

/// The first row below the ones built so far.
int _next() {
  var row = 0;
  while (_row(row).evaluate().isNotEmpty) {
    row++;
  }
  return row;
}

void main() {
  testWidgets('a page standing still has its rows whole', (tester) async {
    final tv = await _pump(tester);
    expect(tv.focused, 'R0 C0');
    expect(_cards(0), greaterThan(4));
    expect(_cards(_next() - 1), _cards(0));
  });

  testWidgets('Down: the row that comes in gets two cards a frame', (
    tester,
  ) async {
    final tv = await _pump(tester);
    final whole = _cards(0);
    await tv.down();
    final coming = _next();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    final counts = <int>[];
    for (var i = 0; i < 40 && (counts.isEmpty || counts.last < whole); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (_row(coming).evaluate().isNotEmpty) counts.add(_cards(coming));
    }
    expect(counts.first, 2);
    for (var i = 1; i < counts.length; i++) {
      expect(counts[i] - counts[i - 1], inInclusiveRange(0, 2));
    }
    expect(counts.last, whole);
    await tester.pumpAndSettle();
    expect(tv.focused, 'R2 C0');
  });

  testWidgets('Down held: the page glides, its rows come in by twos, focus '
      'skips none and stays on screen', (tester) async {
    final tv = await _pump(tester);
    final whole = _cards(0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final seen = [tv.focused];
    final firsts = <int>[];
    var known = _next();
    for (var i = 0; i < 200 && tv.focused != 'R${_rows - 1} C0'; i++) {
      // A remote repeats every 50 ms, three frames
      if (i % 3 == 0) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(tv.focused);
      final card = FocusManager.instance.primaryFocus!.rect;
      expect(card.top, lessThan(540 - 60), reason: tv.focused);
      final next = _next();
      if (next > known) firsts.add(_cards(next - 1));
      known = next;
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(seen.toSet().toList(), [for (var r = 1; r < _rows; r++) 'R$r C0']);
    expect(firsts, isNotEmpty);
    expect(firsts, everyElement(2));
    expect(_cards(_rows - 1), whole);
  });
}
