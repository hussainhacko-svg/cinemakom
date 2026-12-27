import 'dart:async';

import 'package:flutter/services.dart';

/// Hands Dart's errors to the crash reports (docs/CRASHES.md C3).
/// `CrashReports.kt` turns them into reports, filters them and sends them,
/// with Kotlin's and native ones: nothing is sent from Dart.
class CrashReports {
  CrashReports({required this.on});

  /// Android says in `main`'s arguments whether it's catching.
  factory CrashReports.fromArgs(List<String> args) =>
      CrashReports(on: args.contains('--crash-reports'));

  static CrashReports instance = CrashReports(on: false);

  static const _channel = MethodChannel(
    'io.github.sharon_xa.cinemakom/platform',
  );

  /// A widget that can't build fails again at every frame.
  static const mostInOneRun = 10;

  final bool on;
  final _sent = <String>{};

  /// The error's type and where, never its message, which can hold a title or
  /// a path (§5.3). [handled]: the app goes on without that part. [fatal]:
  /// it will never draw. Each error once a run. Never throws.
  void send(
    Object error,
    StackTrace? stack, {
    bool handled = false,
    bool fatal = false,
  }) {
    if (!on || _sent.length >= mostInOneRun) return;
    final type = '${error.runtimeType}';
    final trace = '${stack ?? ''}'.trim();
    final where = trace.split('\n').take(3).join('\n');
    if (!_sent.add('$type\n$where')) return;
    unawaited(
      _invoke({
        'type': type,
        'stack': trace,
        'handled': handled,
        'fatal': fatal,
      }),
    );
  }

  Future<void> _invoke(Map<String, Object> report) async {
    try {
      await _channel.invokeMethod<void>('crashReport', report);
    } on Object {
      // Too early in the start: the record has it, for the next one.
    }
  }
}
