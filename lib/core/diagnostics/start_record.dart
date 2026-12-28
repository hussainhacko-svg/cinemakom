import 'dart:io';

import 'crash_test.dart';
import 'event_log.dart';

/// The steps of a start that Dart writes, in about this order
/// (docs/CRASHES.md §5.1). Android's come before them.
enum StartStep {
  dart('dart'),
  platform('platform'),
  dirs('dirs'),
  run('run'),
  firstFrame('first-frame'),
  settings('settings'),
  database('database'),
  downloads('downloads'),
  home('home'),

  /// Ran normally for [StartRecord.healthyAfter].
  healthy('healthy');

  const StartStep(this.word);

  final String word;
}

/// What the user waits for after the steps: for the times only
/// ([StartRecord.shows]), never in the file, so the last step in a report
/// stays the one that was running.
enum StartMoment {
  /// Home's hero has its titles, or it's the Offline Home.
  content('content'),

  /// The first picture is on screen too.
  picture('picture');

  const StartMoment(this.word);

  final String word;
}

/// How far this start got, in the file Android opened before Flutter
/// (`StartRecord.kt`, which has the format and reads it at the next start).
/// It needs no plugin and no binding, so it works from `main`'s first line.
///
/// A step is written when it begins, so the last one is what was running
/// when the app died. On Linux the runner opens it (`start_record.h`), and
/// `PastStart` reads it. On Windows there's no file yet (step C10): nothing
/// is written.
class StartRecord {
  StartRecord(this.path, {this.lastStart});

  /// From `main`'s arguments (`CinemakomApplication.dartArgs`).
  factory StartRecord.fromArgs(List<String> args) {
    String? value(String name) {
      for (final a in args) {
        if (a.startsWith('--$name=')) return a.substring(name.length + 3);
      }
      return null;
    }

    return StartRecord(value('start-record'), lastStart: value('last-start'));
  }

  static StartRecord instance = StartRecord(null);

  /// How long a start must run to count as a good one (§5.2).
  static const healthyAfter = Duration(seconds: 30);

  final String? path;

  /// How the start before this one ended, for the activity log.
  final String? lastStart;

  final _done = <StartStep>{};

  /// When each step and moment came, in ms since 1970, in order.
  final _times = <(String, int)>[];

  /// [step] begins. Only its first time counts: Home is made again whenever
  /// its tab is.
  void step(StartStep step) {
    if (!_done.add(step)) return;
    if (step == StartStep.healthy) {
      // Nothing to show for 30 s (the language question, no connection).
      _logTimes();
    } else {
      _time(step.word);
    }
    _write('step', step.word);
    crashTestAt(step.word);
  }

  /// Whether [moment] has come in this start.
  bool has(StartMoment moment) => _times.any((t) => t.$1 == moment.word);

  /// [moment] is on screen. The last one logs the start's times.
  void shows(StartMoment moment) {
    if (has(moment)) return;
    _time(moment.word);
    if (moment == StartMoment.picture) _logTimes();
  }

  void _time(String word) =>
      _times.add((word, DateTime.now().millisecondsSinceEpoch));

  bool _logged = false;

  /// One line in the activity log, `start`: how long after the process
  /// began each step came, in ms, and when that was (`tool/start_times.py`
  /// reads it, docs/OPTIMIZATION.md Z1). Where there's no file (Windows),
  /// counted from `main`.
  void _logTimes() {
    if (_logged) return;
    _logged = true;
    final all = [...startTimesBefore(_readFile()), ..._times];
    if (all.isEmpty) return;
    final zero = all.first.$2;
    logEvent(
      'start',
      '${all.map((t) => '${t.$1} ${t.$2 - zero}').join(' · ')} '
          '(ms from $zero)',
    );
  }

  List<String> _readFile() {
    try {
      return path == null ? const [] : File(path!).readAsLinesSync();
    } on Object {
      return const [];
    }
  }

  /// [part] failed and the app goes on without it.
  void problem(String part, Object error) =>
      _write('problem', '$part ${error.runtimeType}');

  /// `main` failed: the app will never draw. The error's type and where,
  /// never its message, which can hold a title or a path (§5.3).
  void failed(Object error, StackTrace stack) =>
      _write('failed', '${error.runtimeType}', '$stack'.trim().split('\n'));

  static const _mostNotes = 50;
  final _notes = <String>[];
  var _written = 0;

  /// What happened in the app, in fixed words: only
  /// `CrashReports.note` calls this. The last [_mostNotes] matter, so now
  /// and then the older ones leave the file.
  void note(String words) {
    final path = this.path;
    if (path == null) return;
    final line = '${DateTime.now().millisecondsSinceEpoch} note $words';
    if (_notes.length == _mostNotes) _notes.removeAt(0);
    _notes.add(line);
    try {
      final file = File(path);
      if (++_written < _mostNotes * 4) {
        file.writeAsStringSync('$line\n', mode: FileMode.append);
        return;
      }
      _written = _notes.length;
      final rest = file
          .readAsLinesSync()
          .where((l) => !l.contains(RegExp(r'^\d+ note ')))
          .toList();
      // Beside it, then in its place: a crash never finds half a file.
      File('$path.new')
        ..writeAsStringSync('${[...rest, ..._notes].join('\n')}\n')
        ..renameSync(path);
    } on Object {
      // As in [_write].
    }
  }

  void _write(String kind, String about, [List<String> trace = const []]) {
    final path = this.path;
    if (path == null) return;
    try {
      final lines = [
        '${DateTime.now().millisecondsSinceEpoch} $kind $about',
        for (final line in trace.take(100)) '\t$line',
      ];
      // At once, but not forced to the disk: it outlives the app, not a
      // power cut, and costs next to nothing.
      File(path)
          .writeAsStringSync('${lines.join('\n')}\n', mode: FileMode.append);
    } on Object {
      // The record must never be the thing that breaks the start.
    }
  }
}

/// The steps the platform wrote in [lines] before Dart's, and when. Android
/// can open the app again in a process that still runs: then only those
/// since the last `activity`.
List<(String, int)> startTimesBefore(List<String> lines) {
  final steps = <(String, int)>[];
  for (final line in lines) {
    final match = RegExp(r'^(\d+) step (\S+)$').firstMatch(line);
    if (match == null) continue;
    final word = match[2]!;
    if (word == 'activity' && steps.any((s) => s.$1 == word)) steps.clear();
    steps.add((word, int.parse(match[1]!)));
  }
  final dart = steps.indexWhere((s) => s.$1 == StartStep.dart.word);
  return dart < 0 ? steps : steps.sublist(0, dart);
}
