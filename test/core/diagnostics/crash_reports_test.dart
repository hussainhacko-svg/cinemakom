import 'package:cinemakom/core/diagnostics/crash_reports.dart';
import 'package:cinemakom/core/diagnostics/diagnostics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
    CrashReports.fromArgs(['--crash-reports'])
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
}
