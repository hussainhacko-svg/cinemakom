// Everything clickable shows the click cursor on desktop (docs/DESKTOP.md
// rule 1, §6): the mouse goes over the centre of every button on each main
// screen, in English and Arabic, at 1280 × 800. Text fields show the text
// cursor. Flutter's own default on desktop is the arrow (§8.1), so a widget
// that forgets to ask for the hand fails here.

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/app_harness.dart';

const _screen = Size(1280, 800);

Rect _globalRect(SemanticsNode node) {
  var rect = node.rect;
  SemanticsNode? n = node;
  while (n != null) {
    if (n.transform != null) {
      rect = MatrixUtils.transformRect(n.transform!, rect);
    }
    n = n.parent;
  }
  return rect;
}

/// The visible buttons, things with a tap action and text fields.
List<({String label, Offset center, bool field})> _targets(
  WidgetTester tester,
) {
  final out = <({String label, Offset center, bool field})>[];
  void visit(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.flagsCollection.isHidden) return;
    final field = d.flagsCollection.isTextField;
    // Material's rail tabs have a tap action and no button flag.
    if (d.flagsCollection.isButton ||
        d.hasAction(SemanticsAction.tap) ||
        field) {
      final r = _globalRect(n);
      final c = r.center;
      if (!r.isEmpty && (Offset.zero & _screen).contains(c)) {
        out.add((
          label: d.label.replaceAll('\n', ' '),
          center: c,
          field: field,
        ));
      }
    }
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

Future<void> _expectHandEverywhere(WidgetTester tester, String screen) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(1279, 799));
  final targets = _targets(tester);
  expect(targets, isNotEmpty, reason: '$screen has no buttons');
  final wrong = <String>[];
  for (final t in targets) {
    await mouse.moveTo(t.center);
    await tester.pump();
    final cursor = RendererBinding.instance.mouseTracker
        .debugDeviceActiveCursor(1);
    final want = t.field ? SystemMouseCursors.text : SystemMouseCursors.click;
    if (cursor != want) wrong.add('"${t.label}" at ${t.center}: $cursor');
  }
  await mouse.moveTo(const Offset(1279, 799));
  await tester.pump();
  await mouse.removePointer();
  expect(wrong, isEmpty, reason: '$screen: no click cursor on');
}

Future<void> _push(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(location);
  await tester.pumpAndSettle();
}

void main() {
  for (final language in ['en', 'ar']) {
    testWidgets(
      'every button shows the click cursor ($language)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpApp(
          tester,
          store: MemoryPreferenceStore({PreferenceKeys.language: language}),
          width: _screen.width,
          height: _screen.height,
          devicePixelRatio: 1,
        );
        await _expectHandEverywhere(tester, 'Home');

        final tabs = [
          Icons.search,
          Icons.video_library_outlined,
          Icons.download_outlined,
          Icons.settings_outlined,
        ];
        for (final (i, icon) in tabs.indexed) {
          await tester.tap(find.byIcon(icon).first);
          await tester.pumpAndSettle();
          await _expectHandEverywhere(tester, 'tab ${i + 2}');
        }

        await tester.tap(find.byIcon(Icons.home_outlined).first);
        await tester.pumpAndSettle();
        await _push(tester, '/home/title/3119279');
        await _expectHandEverywhere(tester, 'Details (movie)');
        await _push(tester, '/home/title/4328');
        await _expectHandEverywhere(tester, 'Details (series)');
        await _push(tester, '/home/genre/1');
        await _expectHandEverywhere(tester, 'Genre');
        semantics.dispose();
      },
      variant: TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.windows,
      }),
    );
  }
}
