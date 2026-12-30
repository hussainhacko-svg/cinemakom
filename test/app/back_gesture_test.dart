// Android's back swipe (predictive back). It isn't an ordinary Back: Android
// tells Flutter where the finger is, and Flutter asks every page whether it
// is the one going away. Only the page on screen may say yes: a page in a tab
// is on top of its own tab, also under a dialog, the player or another tab.

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/app/widgets/confirm_dialog.dart';
import 'package:cinemakom/app/widgets/pressable.dart';
import 'package:cinemakom/features/details/details_screen.dart';
import 'package:cinemakom/features/details/widgets/poster_viewer.dart';
import 'package:cinemakom/features/genre/genre_screen.dart';
import 'package:cinemakom/features/home/home_screen.dart';
import 'package:cinemakom/features/player/player_screen.dart';
import 'package:cinemakom/features/search/search_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_harness.dart';

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
        .read(routerProvider);

Future<void> _push(WidgetTester tester, String location) async {
  _router(tester).push(location);
  await tester.pumpAndSettle();
}

/// What Android's embedder sends, in its own words.
Future<void> _send(WidgetTester tester, String method, [Object? args]) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );

/// A finger from the screen's edge inwards, up to letting go.
Future<void> _drag(WidgetTester tester) async {
  for (final (method, progress) in [
    ('startBackGesture', 0.0),
    ('updateBackGestureProgress', 0.3),
    ('updateBackGestureProgress', 0.7),
  ]) {
    await _send(tester, method, {
      'touchOffset': [5.0 + 100 * progress, 300.0],
      'progress': progress,
      'swipeEdge': 0,
    });
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _swipeBack(WidgetTester tester) async {
  await _drag(tester);
  await _send(tester, 'commitBackGesture');
  await tester.pumpAndSettle();
}

void main() {
  const title = '/home/title/3119279';

  testWidgets('closes the poster, then the title', (tester) async {
    await pumpApp(tester);
    await _push(tester, title);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Pressable && w.label == 'Open the poster',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PosterViewer), findsOneWidget);

    await _swipeBack(tester);
    expect(find.byType(PosterViewer), findsNothing);
    expect(find.byType(DetailsScreen), findsOneWidget);

    await _swipeBack(tester);
    expect(find.byType(DetailsScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('closes a dialog, not the page under it', (tester) async {
    await pumpApp(tester);
    await _push(tester, title);
    final answer = showConfirm(
      tester.element(find.byType(DetailsScreen)),
      title: 'Sure?',
      action: 'Do it',
      keep: 'Keep',
    );
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsOneWidget);

    await _swipeBack(tester);
    expect(find.text('Sure?'), findsNothing);
    expect(await answer, isFalse);
    expect(find.byType(DetailsScreen), findsOneWidget);
  });

  testWidgets('closes the player, not the page it was opened from', (
    tester,
  ) async {
    await pumpApp(tester);
    await _push(tester, title);
    // The player shows a BulbLoader while it opens: no pumpAndSettle.
    _router(tester).push('/watch/3119279');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlayerScreen), findsOneWidget);

    await _drag(tester);
    await _send(tester, 'commitBackGesture');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerScreen), findsNothing);
    expect(find.byType(DetailsScreen), findsOneWidget);
  });

  testWidgets("leaves the other tabs' pages alone", (tester) async {
    await pumpApp(tester);
    await _push(tester, title);
    _router(tester).go('/search');
    await tester.pumpAndSettle();
    await _push(tester, '/search/genre/84');
    expect(find.byType(GenreScreen), findsOneWidget);

    await _swipeBack(tester);
    expect(find.byType(GenreScreen), findsNothing);
    expect(find.byType(SearchScreen), findsOneWidget);

    // Home still has its page. (Looking for it from here proves nothing: a
    // hidden tab's animations stand still, a closing page's too.)
    await tester.tap(findTab('Home'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailsScreen), findsOneWidget);
  });

  testWidgets('still follows the finger, and can be taken back', (
    tester,
  ) async {
    await pumpApp(tester);
    await _push(tester, title);
    final route = ModalRoute.of(tester.element(find.byType(DetailsScreen)))!;

    await _drag(tester);
    expect(route.popGestureInProgress, isTrue);
    expect(route.animation!.value, lessThan(1));

    await _send(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(find.byType(DetailsScreen), findsOneWidget);
    expect(route.animation!.value, 1);
  });
}
