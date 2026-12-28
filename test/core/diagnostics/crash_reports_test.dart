import 'dart:io';

import 'package:cinemakom/core/diagnostics/crash_reports.dart';
import 'package:cinemakom/core/diagnostics/report_notes.dart' show ReportNotes;
import 'package:cinemakom/core/diagnostics/diagnostics.dart';
import 'package:cinemakom/core/diagnostics/start_record.dart';
import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/network/reachability.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/features/player/player_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dart's half of the crash reports (docs/CRASHES.md C3); what they become is
/// `CrashEventsTest.kt`.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('io.github.sharon_xa.cinemakom/platform');
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return null;
    });
  });
  tearDown(() {
    CrashReports.instance = CrashReports(on: false);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  final here = StackTrace.fromString('#0 a (package:cinemakom/a.dart:1:2)\n');

  test('sends the type and where, never the message', () {
    CrashReports.fromArgs(['--crash-reports=on'])
        .send(StateError('SECRET'), here, fatal: true);
    expect(calls.single.method, 'crashReport');
    expect(calls.single.arguments, {
      'type': 'StateError',
      'stack': '#0 a (package:cinemakom/a.dart:1:2)',
      'handled': false,
      'fatal': true,
    });
  });

  test('nothing when Android is not catching', () {
    CrashReports.fromArgs(['--start-record=/x']).send(StateError('x'), here);
    expect(calls, isEmpty);
  });

  test('the same error once a run, and only so many', () {
    final reports = CrashReports(on: true)
      ..send(StateError('one'), here)
      ..send(StateError('two'), here);
    expect(calls, hasLength(1));
    for (var i = 0; i < 50; i++) {
      reports.send(StateError('x'), StackTrace.fromString('#0 f$i (a.dart:1)'));
    }
    expect(calls, hasLength(CrashReports.mostInOneRun));
  });

  test('a channel that is not there yet breaks nothing', () async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    CrashReports(on: true).send(StateError('x'), here);
    await pumpEventQueue();
  });

  test('uncaught errors are sent, a poster that did not load is not', () {
    final flutter = FlutterError.onError;
    final platform = PlatformDispatcher.instance.onError;
    FlutterError.onError = null;
    addTearDown(() {
      FlutterError.onError = flutter;
      PlatformDispatcher.instance.onError = platform;
    });
    CrashReports.instance = CrashReports(on: true);
    installErrorCapture();
    FlutterError.onError!(
      FlutterErrorDetails(exception: StateError('x'), stack: here),
    );
    FlutterError.onError!(
      FlutterErrorDetails(exception: Exception('404'), silent: true),
    );
    PlatformDispatcher.instance.onError!(ArgumentError('x'), here);
    expect(
      [for (final c in calls) (c.arguments as Map)['type']],
      ['StateError', 'ArgumentError'],
    );
  });

  group('notes', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('notes');
      file = File('${dir.path}/1.txt')..writeAsStringSync('5 step home\n');
      StartRecord.instance = StartRecord(file.path);
      CrashReports.instance = CrashReports(on: true);
    });
    tearDown(() {
      StartRecord.instance = StartRecord(null);
      dir.deleteSync(recursive: true);
    });
    List<String> lines() => [
      for (final l in file.readAsLinesSync())
        l.replaceFirst(RegExp(r'^\d+ '), ''),
    ];

    test('go in the start record, each change once', () {
      CrashReports.note(ReportNote.phase, what: PlayerPhase.loading);
      CrashReports.note(ReportNote.http, number: 503);
      CrashReports.note(ReportNote.phase, what: PlayerPhase.loading);
      CrashReports.note(ReportNote.phase, what: PlayerPhase.ready);
      expect(lines(), [
        'step home',
        'note phase loading',
        'note http 503',
        'note phase ready',
      ]);
    });

    test("the network's go there too, to the reports in use", () {
      ReportNotes.add(ReportNote.http, number: 503);
      CrashReports.note(ReportNote.http, number: 503);
      expect(lines(), ['step home', 'note http 503']);
      CrashReports.instance = CrashReports(on: false, available: true);
      ReportNotes.add(ReportNote.http, number: 404);
      expect(lines(), ['step home', 'note http 503']);
    });

    test('nothing is written when reports are off', () {
      CrashReports.instance = CrashReports(on: false, available: true);
      CrashReports.note(ReportNote.http, number: 503);
      expect(lines(), ['step home']);
    });

    test('a long session keeps the steps and the last notes', () {
      for (var i = 0; i < 1000; i++) {
        CrashReports.note(ReportNote.memory, number: i);
      }
      final all = lines();
      expect(all.length, lessThan(202));
      expect(all.first, 'step home');
      expect(all.last, 'note memory 999');
      expect(
        all,
        containsAll([for (var i = 950; i < 1000; i++) 'note memory $i']),
      );
      expect(dir.listSync(), hasLength(1));
    });

    test('Android allows every word there is, and no others', () {
      final filter = File(
        'android/app/src/main/kotlin/io/github/sharon_xa/cinemakom/'
        'ReportFilter.kt',
      ).readAsStringSync();
      Set<String> set(String name) => {
        for (final m in RegExp('"([A-Za-z]+)"').allMatches(
          filter.split('val $name = setOf(')[1].split('\n    )').first,
        ))
          m[1]!,
      };
      expect(set('notes'), {for (final n in ReportNote.values) n.name});
      expect(set('details'), {
        for (final e in <Enum>[
          ...AppLifecycleState.values,
          ...ReportPage.values,
          ...ReportWord.values,
          ...PlayerPhase.values,
          ...ReachState.values,
          ...DownloadStatus.values,
        ])
          e.name,
      });
    });

    test('a page says what it is, never which', () {
      expect(
        [
          for (final path in [
            '/home',
            '/home/title/3141592',
            '/search/person/77',
            '/downloads/saved/9',
            '/watch/123',
            '/settings/log',
            '/welcome',
            '/what',
            '/',
          ])
            ReportPage.of(path).name,
        ],
        [
          'home', 'title', 'list', 'list', 'watch', 'log', //
          'language', 'other', 'other',
        ],
      );
    });
  });

  test("Cinemana that can't be reached isn't a crash; its answers are", () {
    CrashReports.instance = CrashReports(on: true);
    for (final kind in ApiErrorKind.values) {
      CrashReports.instance.send(ApiException(kind), here);
      if (kind.isConnection) expect(calls, isEmpty, reason: kind.name);
      calls.clear();
      CrashReports.instance = CrashReports(on: true);
    }
    CrashReports.instance.send(const ApiException(ApiErrorKind.http), here);
    expect(calls, hasLength(1));
  });

  group('the switch', () {
    Future<ProviderContainer> open(MemoryPreferenceStore store) async {
      final c = ProviderContainer(
        overrides: [preferenceStoreProvider.overrideWith((ref) => store)],
      );
      addTearDown(c.dispose);
      await c.read(preferenceStoreProvider.future);
      return c;
    }

    test('tells Android at once, and is remembered', () async {
      CrashReports.instance = CrashReports.fromArgs(['--crash-reports=on']);
      final store = MemoryPreferenceStore();
      final c = await open(store);
      expect(c.read(settingsProvider).crashReports, isTrue);
      calls.clear();
      await c.read(settingsProvider.notifier).setCrashReports(false);
      expect(calls.single.method, 'crashReportsOn');
      expect(calls.single.arguments, {'on': false});
      expect(store.getInt(PreferenceKeys.crashReports), 0);
      CrashReports.instance.send(StateError('x'), here);
      expect(calls, hasLength(1));
    });

    test('a restored backup turns them off again', () async {
      CrashReports.instance = CrashReports.fromArgs(['--crash-reports=on']);
      final store = MemoryPreferenceStore();
      await store.setInt(PreferenceKeys.crashReports, 0);
      (await open(store)).read(settingsProvider);
      expect(calls.first.arguments, {'on': false});
    });

    test('a build that sends nothing says nothing', () async {
      (await open(MemoryPreferenceStore())).read(settingsProvider);
      expect(CrashReports.instance.available, isFalse);
      expect(calls, isEmpty);
    });
  });
}
