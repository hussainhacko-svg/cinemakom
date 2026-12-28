import 'dart:io';

import 'package:cinemakom/core/diagnostics/desktop_reports.dart';
import 'package:cinemakom/core/network/report_sender.dart';
import 'package:cinemakom/features/recovery/recovery_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The recovery screen on Linux (docs/CRASHES.md §5.2, §6.10).
void main() {
  late Directory state;
  late bool online;
  late List<String> asked;

  setUp(() {
    state = Directory.systemTemp.createTempSync('recovery');
    online = true;
    asked = [];
  });
  tearDown(() => state.deleteSync(recursive: true));

  Future<DesktopReports> open(
    WidgetTester tester, {
    String address = 'https://key@relay/1',
    String language = 'en',
    bool on = true,
    Size size = const Size(1280, 720),
    double text = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('io.github.sharon_xa.cinemakom/recovery'),
      (call) async {
        asked.add(call.method);
        return null;
      },
    );
    final reports = DesktopReports(
      state: state.path,
      address: address,
      sender: _Relay(() => online),
    )..language = language;
    if (!on) reports.turn(on: false);
    await tester.pumpWidget(RecoveryApp(reports: reports, version: '3.1.1+7'));
    await tester.pumpAndSettle();
    return reports;
  }

  void waits(DesktopReports reports) =>
      File('${state.path}/crashes/waiting/1.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"event_id":"a"}');

  testWidgets('what happened, Send report and Try again', (tester) async {
    await open(tester);
    expect(find.text('Cinemakom closed unexpectedly'), findsOneWidget);
    expect(find.text('Your library and downloads are safe.'), findsOneWidget);
    expect(find.text('3.1.1+7'), findsOneWidget);
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Sent. Thank you.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(asked, ['tryAgain']);
  });

  testWidgets('Enter presses the first button, Tab goes on', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Sent. Thank you.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(asked, ['tryAgain']);
  });

  testWidgets('no connection: later with reports on, not with them off', (
    tester,
  ) async {
    online = false;
    waits(await open(tester));
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text('No connection. It will be sent later.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    waits(await open(tester, on: false));
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(
      find.text('No connection. Try again when you’re online.'),
      findsOneWidget,
    );
    // And it can be pressed again.
    online = true;
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Sent. Thank you.'), findsOneWidget);
  });

  testWidgets('a build that sends nothing has only Try again', (tester) async {
    await open(tester, address: '');
    expect(find.text('Send report'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(asked, ['tryAgain']);
  });

  testWidgets('Arabic, a small window, twice the text', (tester) async {
    await open(tester, language: 'ar', size: const Size(480, 400), text: 2);
    expect(find.text('أُغلق سينماكم بشكل غير متوقع'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('إرسال تقرير'))),
      TextDirection.rtl,
    );
    await tester.ensureVisible(find.text('المحاولة مجددًا'));
    await tester.tap(find.text('المحاولة مجددًا'));
    expect(asked, ['tryAgain']);
  });
}

class _Relay implements ReportSender {
  _Relay(this.online);
  final bool Function() online;

  @override
  String get address => '';

  @override
  Future<bool> send(Map<String, Object?> report) async => online();
}
