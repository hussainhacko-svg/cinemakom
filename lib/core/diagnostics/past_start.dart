import 'dart:io';

import 'package:path/path.dart' as p;

/// A start of the app read back from its record on desktop, for the reports
/// (docs/CRASHES.md §6.10). Android's is `Start` in `StartRecord.kt`, with
/// the same format and the same meaning of [lastStep]. Which starts went
/// badly is the runner's to say (`linux/runner/start_record.h`): Dart may
/// never have run.
class PastStart {
  PastStart._(this.file);

  /// Lines cut short by the app's death are skipped.
  factory PastStart.parse(List<String> lines, {File? file}) {
    final start = PastStart._(file);
    for (final line in lines) {
      if (line.startsWith('\t')) {
        start.trace.add(line.substring(1));
        continue;
      }
      final a = line.indexOf(' ');
      final b = a < 0 ? -1 : line.indexOf(' ', a + 1);
      final time = a < 0 ? null : int.tryParse(line.substring(0, a));
      if (b < 0 || time == null) continue;
      final about = line.substring(b + 1);
      start.startedAt ??= time;
      switch (line.substring(a + 1, b)) {
        case 'version':
          start.version = about;
        case 'step':
          start.steps.add(about);
        case 'failed':
          start.failed = about;
          start.trace.clear();
        case 'died':
          start.died = about;
        case 'reported':
          start.reported = true;
          continue;
        case 'note':
          start.notes.add((time, about));
      }
      start.endedAt = time;
    }
    return start;
  }

  /// `null` when it can't be read.
  static PastStart? read(File file) {
    try {
      return PastStart.parse(file.readAsLinesSync(), file: file);
    } on Object {
      return null;
    }
  }

  /// Every start in [dir], oldest first, this one included.
  static List<PastStart> all(Directory dir) {
    try {
      final files = [
        for (final f in dir.listSync().whereType<File>())
          if (int.tryParse(p.basenameWithoutExtension(f.path)) case final n?)
            (n, f),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (final (_, f) in files) ?read(f)];
    } on Object {
      return const [];
    }
  }

  final File? file;
  String? version;
  final steps = <String>[];

  /// The Dart error that ended `main`, and where.
  String? failed;
  final trace = <String>[];

  /// `native`: the crash catcher saw it.
  String? died;

  /// [failed] has been made into a report.
  bool reported = false;
  int? startedAt;
  int? endedAt;

  /// What happened in the app, in fixed words (`ReportNote`), and when.
  final notes = <(int, String)>[];

  /// Where it had got to. The first frame is told only once it's on screen,
  /// and the parts after it may have begun by then.
  String? get lastStep {
    for (final (i, step) in steps.indexed.toList().reversed) {
      if (step != 'first-frame' || (i > 0 && steps[i - 1] == 'run')) {
        return step;
      }
    }
    return steps.lastOrNull;
  }

  /// For the activity log: `3.1.1+5031, last step plugins, died native`.
  @override
  String toString() => [
    version ?? 'unknown version',
    'last step ${lastStep ?? 'none'}',
    if (failed != null) 'failed $failed',
    if (died != null) 'died $died',
  ].join(', ');
}
