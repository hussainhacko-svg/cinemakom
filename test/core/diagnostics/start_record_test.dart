import 'dart:io';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/diagnostics/start_record.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dart's half of the start record (docs/CRASHES.md C2). Android's half, and
/// reading it back, is `StartRecordTest.kt`; both check the same format.
void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('start-record');
    file = File('${dir.path}/7.txt')..writeAsStringSync('5 step plugins\n');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// The lines without their times, which must be there.
  List<String> lines() => [
    for (final l in file.readAsLinesSync())
      l.startsWith('\t') ? l : l.replaceFirst(RegExp(r'^\d+ '), ''),
  ];

  test("goes on in Android's file, each step once", () {
    StartRecord.fromArgs(['--start-record=${file.path}'])
      ..step(StartStep.dart)
      ..step(StartStep.firstFrame)
      ..step(StartStep.home)
      ..step(StartStep.home);
    expect(lines(), [
      'step plugins',
      'step dart',
      'step first-frame',
      'step home',
    ]);
  });

  test('a failure keeps the type and where, never the message', () {
    StartRecord(file.path)
      ..problem('platform', StateError('SECRET'))
      ..failed(
        const FileSystemException('SECRET', '/home/SECRET'),
        StackTrace.fromString('#0 main (main.dart:1)\n#1 run (main.dart:2)\n'),
      );
    expect(lines().skip(1), [
      'problem platform StateError',
      'failed FileSystemException',
      '\t#0 main (main.dart:1)',
      '\t#1 run (main.dart:2)',
    ]);
  });

  test('how the last start ended comes from Android', () {
    final record = StartRecord.fromArgs(['--last-start=3.1.1, last step dart']);
    expect(record.lastStart, '3.1.1, last step dart');
    expect(record.path, isNull);
  });

  test('the times go in the activity log, once, from the process on', () {
    file.writeAsStringSync('5 version 1+1\n5 step process\n9 step plugins\n');
    StartRecord(file.path)
      ..step(StartStep.dart)
      ..step(StartStep.home)
      ..shows(StartMoment.content)
      ..shows(StartMoment.content)
      ..shows(StartMoment.picture)
      ..step(StartStep.healthy);
    final said = EventLog.instance.recent.where((e) => e.tag == 'start');
    expect(
      said.single.message,
      matches(
        r'^process 0 · plugins 4 · dart \d+ · home \d+ · content \d+ · '
        r'picture \d+ \(ms from 5\)$',
      ),
    );
    // The file keeps the steps only: a report's last step is one of them.
    expect(lines(), isNot(contains(contains('content'))));
  });

  test('no content for 30 s: the times are logged without it', () {
    StartRecord(null)
      ..step(StartStep.dart)
      ..step(StartStep.healthy);
    final said = EventLog.instance.recent.where((e) => e.tag == 'start');
    expect(said.single.message, matches(r'^dart 0 \(ms from \d+\)$'));
  });

  test('opened again in the same process: from the last activity', () {
    expect(
      startTimesBefore([
        '1 version 1+1', '1 step process', '2 step activity', '3 step dart', //
        '4 step home', '90 step activity', '91 step engine', '92 step dart',
        'cut sho',
      ]),
      [('activity', 90), ('engine', 91)],
    );
  });

  test('no file, or one that cannot be written: nothing happens', () {
    StartRecord.fromArgs(const []).step(StartStep.dart);
    StartRecord('${dir.path}/none/1.txt').step(StartStep.dart);
    expect(dir.listSync(), hasLength(1));
  });
}
