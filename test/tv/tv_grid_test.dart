import 'package:cinemakom/app/l10n/app_localizations.dart';
import 'package:cinemakom/app/widgets/media_image.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_providers.dart';
import 'package:cinemakom/core/network/reachability_providers.dart';
import 'package:cinemakom/data/paging/media_sources.dart';
import 'package:cinemakom/data/paging/paged_media.dart';
import 'package:cinemakom/tv/focus/tv_screen.dart';
import 'package:cinemakom/tv/theme/tv_text.dart';
import 'package:cinemakom/tv/tv_keys.dart';
import 'package:cinemakom/tv/widgets/tv_card_turns.dart';
import 'package:cinemakom/tv/widgets/tv_image.dart';
import 'package:cinemakom/tv/widgets/tv_paged_grid.dart';
import 'package:cinemakom/tv/widgets/tv_poster_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_reachability.dart';
import '../repositories/fake_api_client.dart';
import 'tv_driver.dart';

// A TV grid that gets more titles while it moves (docs/OPTIMIZATION.md Z6).

const _source = FeaturedSource();
final _paged = pagedMediaProvider(_source);

/// Pages of 30 titles, "P1 C7", without end.
FakeApiClient _api() => fixtureApi([
  FakeApiClient.path(
    'featuredMovies/',
    (ApiRequest r) => [
      for (var i = 0; i < 30; i++)
        {
          'nb': '${requestedPage(r) * 100 + i + 1}',
          'en_title': 'P${requestedPage(r)} C$i',
          'kind': '1',
          'year': '2026',
        },
    ],
  ),
]);

Future<(TvDriver, ProviderContainer)> _pump(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(1920, 1080)
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        apiClientProvider.overrideWithValue(_api()),
        reachabilityProvider.overrideWith((ref) => FakeReachability()),
        networkImagesProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        theme: buildMarqueeTvTheme(arabic: false),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        shortcuts: tvShortcuts,
        home: Scaffold(
          body: TvScreen(
            builder: (context, scroll) => CustomScrollView(
              controller: scroll,
              slivers: [
                TvPagedGrid(
                  order: 0,
                  initial: true,
                  source: _source,
                  onOpen: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    TvDriver(tester),
    ProviderScope.containerOf(tester.element(find.byType(TvPagedGrid))),
  );
}

int get _whole => find.byType(TvImage, skipOffstage: false).evaluate().length;

void main() {
  testWidgets('a page that loads and arrives leaves the cards there alone, '
      'and they still load the next one', (tester) async {
    final (tv, container) = await _pump(tester);
    expect(tv.focused, 'P0 C0');
    expect(container.read(_paged).items, hasLength(30));
    final there = {
      ...find.byType(TvPosterCard, skipOffstage: false).evaluate(),
    };
    expect(there.length, greaterThan(12));
    var rebuilt = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      if (there.contains(e)) rebuilt++;
    };
    try {
      await container.read(_paged.notifier).loadMore();
      await tester.pumpAndSettle();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(container.read(_paged).items, hasLength(60));
    expect(rebuilt, 0);
    // The third page loads near the end of the second, not of the first
    await tv.press(LogicalKeyboardKey.arrowDown, times: 4);
    expect(tv.focused, 'P0 C24');
    expect(container.read(_paged).items, hasLength(60));
    await tv.press(LogicalKeyboardKey.arrowDown, times: 4);
    expect(container.read(_paged).items, hasLength(90));
  });

  testWidgets('Down held: cards come in by twos, focus skips none and is '
      'always on a card of the grid', (tester) async {
    final (tv, _) = await _pump(tester);
    var whole = _whole;
    final steps = <int>[];
    final seen = <String>[];
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    for (var i = 0; i < 150; i++) {
      if (i % 3 == 0) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.pump(const Duration(milliseconds: 16));
      steps.add(_whole - whole);
      whole = _whole;
      if (seen.isEmpty || seen.last != tv.focused) seen.add(tv.focused);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(steps.reduce((a, b) => a > b ? a : b), TvCardTurns.perFrame);
    final rows = [
      for (final s in seen)
        int.parse(s.split(' C')[0].substring(1)) * 5 +
            int.parse(s.split(' C')[1]) ~/ 6,
    ];
    expect(rows.length, greaterThan(10));
    expect(rows, [for (var i = 0; i < rows.length; i++) rows.first + i]);
    // Everything is whole once it stands still
    expect(
      _whole,
      find.byType(TvPosterCard, skipOffstage: false).evaluate().length,
    );
  });
}
