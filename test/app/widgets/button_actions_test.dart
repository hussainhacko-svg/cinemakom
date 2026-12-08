// Every button TalkBack announces can be pressed with it: on the phone's
// main screens, in English and Arabic, each semantics node with the button
// flag has a tap action. A [Pressable] with a label once dropped its ink
// well's actions (excludeSemantics) and gave none back, so posters read
// "button" and did nothing on a double tap (found 2026-12-07 driving the
// release APK through uiautomator, tool/android_smoke.py).

import 'package:cinemakom/app/app.dart';
import 'package:cinemakom/app/router.dart';
import 'package:cinemakom/core/storage/preferences.dart';

import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_harness.dart';

/// The labels of enabled, visible buttons with no tap action.
List<String> _dead(WidgetTester tester) {
  final out = <String>[];
  var buttons = 0;
  void visit(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.flagsCollection.isHidden) return;
    final disabled = d.flagsCollection.isEnabled == Tristate.isFalse;
    if (d.flagsCollection.isButton && !disabled) {
      buttons++;
      if (!d.hasAction(SemanticsAction.tap)) {
        out.add(d.label.replaceAll('\n', ' '));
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
  expect(buttons, greaterThan(0), reason: 'no buttons at all');
  return out;
}

Future<void> _push(WidgetTester tester, String location) async {
  ProviderScope.containerOf(tester.element(find.byType(CinemakomApp)))
      .read(routerProvider)
      .push(location);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the first launch language choices can be pressed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, store: MemoryPreferenceStore());
    expect(_dead(tester), isEmpty, reason: 'buttons TalkBack cannot press');
    semantics.dispose();
  });

  for (final language in ['en', 'ar']) {
    testWidgets('every button can be pressed by TalkBack ($language)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        store: MemoryPreferenceStore({PreferenceKeys.language: language}),
      );
      final dead = <String, List<String>>{'Home': _dead(tester)};
      final tabs = [
        Icons.search,
        Icons.video_library_outlined,
        Icons.download_outlined,
        Icons.settings_outlined,
      ];
      for (final (i, icon) in tabs.indexed) {
        await tester.tap(find.byIcon(icon).first);
        await tester.pumpAndSettle();
        dead['tab ${i + 2}'] = _dead(tester);
      }
      // A picker dialog: Settings' language row.
      await tester.tap(
        find.text(language == 'en' ? 'Language' : 'اللغة').first,
      );
      await tester.pumpAndSettle();
      dead['the language picker'] = _dead(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.home_outlined).first);
      await tester.pumpAndSettle();
      await _push(tester, '/home/title/3119279');
      dead['Details (movie)'] = _dead(tester);
      await _push(tester, '/home/title/4328');
      dead['Details (series)'] = _dead(tester);
      await _push(tester, '/home/genre/1');
      dead['Genre'] = _dead(tester);
      dead.removeWhere((_, labels) => labels.isEmpty);
      expect(dead, isEmpty, reason: 'buttons TalkBack cannot press');
      semantics.dispose();
    });
  }
}
