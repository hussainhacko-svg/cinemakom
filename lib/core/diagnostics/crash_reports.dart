import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../network/api_exception.dart';
import 'desktop_reports.dart';
import 'start_record.dart';

/// What a report may say happened before it: fixed words, never a title, a
/// search, an ID or a path (docs/CRASHES.md §5.3). A detail can only be an
/// enum's name or a number, and `ReportFilter.kt` drops any word it doesn't
/// have.
enum ReportNote {
  /// `AppLifecycleState`.
  app,

  /// [ReportPage].
  page,

  /// `open` or `close`.
  player,

  /// `PlayerPhase`.
  phase,

  /// 1080.
  quality,

  /// The engine said something went wrong.
  engine,

  /// Which attempt.
  recover,

  /// `ReachState`.
  network,

  /// The status of a request that failed: 503.
  http,

  /// `DownloadStatus`.
  download,

  /// MB in use.
  memory,
}

enum ReportPage {
  language,
  home,
  search,
  library,
  downloads,
  settings,
  title,
  list,
  watch,
  log,
  other;

  /// The page at [path], without its ID.
  static ReportPage of(String path) {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.contains('title')) return title;
    if (parts.contains('log')) return log;
    if (parts.any(const {'genre', 'person', 'list', 'saved'}.contains)) {
      return list;
    }
    return switch (parts.firstOrNull) {
      'welcome' => language,
      final first => values.asNameMap()[first] ?? other,
    };
  }
}

/// Hands Dart's errors to the crash reports (docs/CRASHES.md C3).
/// On Android `CrashReports.kt` turns them into reports, filters them and
/// sends them, with Kotlin's and native ones; on Linux [DesktopReports] does.
class CrashReports {
  CrashReports({required this.on, bool? available, this.desktop})
    : available = available ?? on;

  factory CrashReports.onDesktop(DesktopReports desktop) => CrashReports(
    on: desktop.on,
    available: desktop.available,
    desktop: desktop,
  );

  /// Android says in `main`'s arguments whether it's catching.
  factory CrashReports.fromArgs(List<String> args) => CrashReports(
    on: args.contains('--crash-reports=on'),
    available: args.any((a) => a.startsWith('--crash-reports=')),
  );

  static CrashReports instance = CrashReports(on: false);

  static const _channel = MethodChannel(
    'io.github.sharon_xa.cinemakom/platform',
  );

  /// A widget that can't build fails again at every frame.
  static const mostInOneRun = 10;

  /// Linux.
  final DesktopReports? desktop;

  /// The build has an address to send to, so Settings has the switch.
  final bool available;

  bool on;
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
    // Away from Cinemana's network every request fails: that's no crash.
    if (error is ApiException && error.isConnection) return;
    final type = '${error.runtimeType}';
    final trace = '${stack ?? ''}'.trim();
    final where = trace.split('\n').take(3).join('\n');
    if (!_sent.add('$type\n$where')) return;
    if (desktop case final desktop?) {
      desktop.dartError(type, trace, handled: handled, fatal: fatal);
      return;
    }
    unawaited(
      _invoke('crashReport', {
        'type': type,
        'stack': trace,
        'handled': handled,
        'fatal': fatal,
      }),
    );
  }

  /// Settings → Help. Off stops the catching and deletes what waits to be
  /// sent. Android keeps the choice in a file it can read before Flutter.
  void turn({required bool on}) {
    if (!available || on == this.on) return;
    this.on = on;
    if (desktop case final desktop?) return desktop.turn(on: on);
    unawaited(_invoke('crashReportsOn', {'on': on}));
  }

  /// The app's language, for the recovery screen and the report. Android
  /// can't read the settings before Flutter. Also in a build that sends
  /// nothing: it has the recovery screen too.
  void language(String code) {
    if (desktop case final desktop?) {
      desktop.language = code;
      return;
    }
    if (!available && !Platform.isAndroid) return;
    unawaited(_invoke('appLanguage', {'code': code}));
  }

  final _last = <ReportNote, String>{};

  /// Something happened, for the reports after it. [what] is an enum's name.
  /// Kept in the start record, which outlives any crash; nothing is written
  /// when reports are off, or when it's what [note] said last time.
  static void note(ReportNote note, {Enum? what, int? number}) {
    final reports = instance;
    if (!reports.on) return;
    final line = [note.name, ?what?.name, ?number?.toString()].join(' ');
    if (reports._last[note] == line) return;
    reports._last[note] = line;
    StartRecord.instance.note(line);
  }

  Future<void> _invoke(String method, Map<String, Object> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on Object {
      // Too early in the start: the record has it, for the next one.
    }
  }
}

/// `player open` and `player close`, `engine error`.
enum ReportWord { open, close, error }
