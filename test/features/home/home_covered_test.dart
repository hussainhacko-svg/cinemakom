import 'package:cinemakom/app/widgets/media_row.dart';
import 'package:cinemakom/app/widgets/poster_card.dart';
import 'package:cinemakom/features/details/details_screen.dart';
import 'package:cinemakom/features/home/home_screen.dart';
import 'package:cinemakom/features/home/widgets/home_hero.dart';
import 'package:cinemakom/tv/screens/details/tv_details_screen.dart';
import 'package:cinemakom/tv/screens/home/tv_home_hero.dart';
import 'package:cinemakom/tv/screens/home/tv_home_screen.dart';
import 'package:cinemakom/tv/widgets/tv_row.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';
import '../../tv/tv_driver.dart';

/// Runs [action] and gives the widgets it rebuilt, of those there before it.
Future<Set<Type>> _rebuilt(
  WidgetTester tester,
  Future<void> Function() action,
) async {
  final before = <Element>{};
  void visit(Element element) {
    before.add(element);
    element.visitChildren(visit);
  }

  visit(tester.binding.rootElement!);
  final types = <Type>{};
  debugOnRebuildDirtyWidget = (element, _) {
    if (before.contains(element)) types.add(element.widget.runtimeType);
  };
  try {
    await action();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return types;
}

/// A page over Home doesn't rebuild it, opening or closing
/// (docs/OPTIMIZATION.md §2.1).
void main() {
  testWidgets('a title over Home, then back: Home is not rebuilt', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    final poster = find.byType(PosterCard).first;
    await tester.ensureVisible(poster);
    await tester.pumpAndSettle();

    final opening = await _rebuilt(tester, () async {
      await tester.tap(poster);
      await tester.pumpAndSettle();
    });
    expect(find.byType(DetailsScreen), findsOneWidget);
    final closing = await _rebuilt(tester, () async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });
    expect(find.byType(DetailsScreen), findsNothing);
    for (final rebuilt in [opening, closing]) {
      expect(rebuilt, isNotEmpty);
      for (final type in [HomeScreen, HomeHero, SourceRow, MediaRow]) {
        expect(rebuilt, isNot(contains(type)));
      }
    }
  });

  testWidgets('the hero stands still while a title covers it', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    final hero = find.descendant(
      of: find.byType(HomeHero, skipOffstage: false),
      matching: find.byType(PageView, skipOffstage: false),
      skipOffstage: false,
    );
    double? page() => tester.widget<PageView>(hero).controller?.page;
    final start = page()!;
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    final moved = page()!;
    expect(moved, greaterThan(start), reason: 'on screen it advances');

    final poster = find.byType(PosterCard).first;
    await tester.ensureVisible(poster);
    await tester.tap(poster);
    await tester.pumpAndSettle();
    final covered = page()!;
    await tester.pump(const Duration(seconds: 40));
    await tester.pumpAndSettle();
    expect(page(), covered);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(page(), greaterThan(covered), reason: 'and goes on after it');
  });

  testWidgets('TV: a title over Home, then Back: Home is not rebuilt', (
    tester,
  ) async {
    await pumpApp(tester, tv: true);
    final tv = TvDriver(tester);
    await tv.down();
    final opening = await _rebuilt(tester, () async {
      await tv.press(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    });
    expect(find.byType(TvDetailsScreen), findsOneWidget);
    final closing = await _rebuilt(tester, () async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });
    expect(find.byType(TvDetailsScreen), findsNothing);
    for (final rebuilt in [opening, closing]) {
      expect(rebuilt, isNotEmpty);
      for (final type in [TvHomeScreen, TvHomeHero, TvPosterRow]) {
        expect(rebuilt, isNot(contains(type)));
      }
    }
  });
}
