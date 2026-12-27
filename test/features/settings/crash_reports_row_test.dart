import 'package:cinemakom/core/diagnostics/crash_reports.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/features/settings/widgets/settings_group.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';

/// Settings → Help → Send crash reports on phones and desktop (the TV's row
/// is in tv_tabs_test.dart; docs/CRASHES.md C4).
void main() {
  tearDown(() => CrashReports.instance = CrashReports(on: false));

  for (final (code, label, on, off, settings, note) in [
    (
      'en',
      'Send crash reports',
      'On',
      'Off',
      'Settings',
      'Never what you watch',
    ),
    ('ar', 'إرسال تقارير الأعطال', 'مفعّل', 'متوقف', 'الإعدادات', 'ولا يرسل'),
  ]) {
    testWidgets('the row turns reports off and on ($code)', (tester) async {
      final sent = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('io.github.sharon_xa.cinemakom/platform'),
        (call) async {
          if (call.method == 'crashReportsOn') sent.add(call.arguments);
          return null;
        },
      );
      CrashReports.instance = CrashReports(on: true);
      final store = MemoryPreferenceStore({PreferenceKeys.language: code});
      await pumpApp(tester, store: store);
      await tapTab(tester, settings);
      final row = find.widgetWithText(SettingsRow, label);
      await tester.scrollUntilVisible(row, 200, scrollable: pageScroll);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      Finder says(String value) =>
          find.descendant(of: row, matching: find.text(value));
      expect(says(on), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(says(off), findsOneWidget);
      expect(store.getInt(PreferenceKeys.crashReports), 0);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(says(on), findsOneWidget);
      expect(sent, [
        {'on': false},
        {'on': true},
      ]);
      await tester.scrollUntilVisible(
        find.textContaining(note),
        200,
        scrollable: pageScroll,
      );
    });
  }

  testWidgets('no row where the build sends nothing', (tester) async {
    await pumpApp(tester);
    await tapTab(tester, 'Settings');
    await tester.scrollUntilVisible(
      find.text('Report a bug'),
      200,
      scrollable: pageScroll,
    );
    expect(find.text('Send crash reports'), findsNothing);
  });
}
