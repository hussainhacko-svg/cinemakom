import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/features/browse/media_list_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';
import '../../repositories/fake_api_client.dart';

void main() {
  testWidgets("See all of a group Cinemana sends no pages of: Home's titles", (
    tester,
  ) async {
    await pumpApp(
      tester,
      api: fixtureApi([
        FakeApiClient.path('videoListPagination/', (ApiRequest _) => []),
      ]),
    );
    final seeAll = find.text('See all').first;
    await tester.dragUntilVisible(
      seeAll,
      find.byType(CustomScrollView).first,
      const Offset(0, -200),
    );
    await tester.ensureVisible(seeAll);
    await tester.pumpAndSettle();
    await tester.tap(seeAll);
    await tester.pumpAndSettle();
    final list = find.byType(MediaListScreen);
    expect(list, findsOneWidget);
    // The group's six on Home, in the fixture.
    expect(
      find.descendant(of: list, matching: find.byType(PosterCard)),
      findsNWidgets(6),
    );
  });
}
