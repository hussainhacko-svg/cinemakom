// The fake clock the downloads tests run on (fake_time.dart).

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_time.dart';

Future<void> _wait(int ms) => Future.delayed(Duration(milliseconds: ms));

void main() {
  var made = 0;
  setUpInFakeTime(() => Timer(const Duration(milliseconds: 5), () => made++));
  setUp(() => made = 0);

  testInFakeTime('a wait lets through what is due by then, nothing '
      'later', () async {
    final rang = <int>[];
    for (final ms in [19, 21]) {
      Timer(Duration(milliseconds: ms), () => rang.add(ms));
    }
    // A busy PC: the real clock runs on, the test's doesn't.
    sleep(const Duration(milliseconds: 60));
    await _wait(20);
    expect(rang, [19]);
    await _wait(1);
    expect(rang, [19, 21]);
    expect(fakeElapsed(), const Duration(milliseconds: 21));
  });

  testInFakeTime('setUp is inside it', () async {
    expect(made, 0);
    await _wait(6);
    expect(made, 1);
  });

  testInFakeTime('files are real, and done without a wait', () async {
    final dir = Directory.systemTemp.createTempSync('instant');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'a', 'b.txt'));
    await file.parent.create(recursive: true);
    await file.writeAsString('hello');
    expect(await file.length(), 5);
    final moved = await file.rename(p.join(dir.path, 'a', 'c.txt'));
    expect(await file.exists(), isFalse);
    expect([await for (final e in moved.parent.list()) e.path], [moved.path]);
    await moved.delete();
    expect(await moved.parent.list().isEmpty, isTrue);
    await expectLater(moved.delete(), throwsA(isA<PathNotFoundException>()));
    expect(fakeElapsed(), lessThan(const Duration(milliseconds: 20)));
  });

  testInFakeTime('a file call it does not have says so', () {
    expect(() => File('x').openRead(), throwsUnimplementedError);
  });
}
