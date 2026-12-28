import 'package:cinemakom/app/l10n/app_localizations.dart';
import 'package:cinemakom/app/theme/marquee_theme.dart';
import 'package:cinemakom/app/widgets/media_row.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _items = [
  for (var i = 0; i < 20; i++)
    MediaItem(
      id: '$i',
      title: LocalizedText(en: 'Title $i'),
      kind: VideoKind.movies,
    ),
];

Finder _cards(String row) => find.descendant(
  of: find.ancestor(
    of: find.text(row, skipOffstage: false),
    matching: find.byType(MediaRow, skipOffstage: false),
  ),
  matching: find.byType(PosterCard, skipOffstage: false),
  skipOffstage: false,
);

/// A page of rows, on a phone-sized screen.
Future<ScrollController> _pumpRows(WidgetTester tester, {int rows = 12}) async {
  final page = ScrollController();
  addTearDown(page.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildMarqueeTheme(arabic: false),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Material(
          child: ListView.builder(
            controller: page,
            itemCount: rows,
            itemBuilder: (_, i) => MediaRow(title: 'ROW $i', items: _items),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return page;
}

void main() {
  testWidgets('a page standing still builds its rows whole, at once', (
    tester,
  ) async {
    final page = await _pumpRows(tester);
    expect(_cards('ROW 0').evaluate().length, greaterThan(2));
    // Nor when it's put somewhere else without scrolling.
    page.jumpTo(1500);
    await tester.pump();
    final row = find.byType(MediaRow).evaluate().last.widget as MediaRow;
    expect(_cards(row.title).evaluate().length, greaterThan(2));
  });

  testWidgets('a row that comes in while the page scrolls gets two cards a '
      'frame, then all of them', (tester) async {
    await _pumpRows(tester);
    final before = tester
        .widgetList<MediaRow>(find.byType(MediaRow, skipOffstage: false))
        .map((r) => r.title)
        .toSet();
    final finger = await tester.startGesture(const Offset(200, 500));
    String? coming;
    final counts = <int>[];
    for (var i = 0; i < 60; i++) {
      if (coming == null) await finger.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 8));
      coming ??= tester
          .widgetList<MediaRow>(find.byType(MediaRow, skipOffstage: false))
          .map((r) => r.title)
          .where((t) => !before.contains(t))
          .firstOrNull;
      if (coming != null) counts.add(_cards(coming).evaluate().length);
      if (counts.length == 10) break;
    }
    await finger.up();
    expect(coming, isNotNull);
    expect(counts.first, 2);
    for (var i = 1; i < counts.length; i++) {
      expect(counts[i] - counts[i - 1], inInclusiveRange(0, 2));
    }
    expect(counts.last, _cards('ROW 0').evaluate().length);
  });
}
