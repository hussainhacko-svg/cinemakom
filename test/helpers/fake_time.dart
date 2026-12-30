import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'instant_files.dart';

FakeAsync? _time;

/// How far the running [testInFakeTime] test's clock has gone, for code that
/// measures with a `Stopwatch` (fake time doesn't reach one).
Duration fakeElapsed() => _time?.elapsed ?? Duration.zero;

/// A [test] whose clock is fake and whose files answer at once
/// ([InstantFiles]), so nothing in it depends on how busy the PC is: a wait
/// of 20 ms lets everything due in 20 ms finish, however long that takes,
/// and nothing due later. Waits take no real time either.
///
/// The body is an ordinary async test. It can't wait for anything real (a
/// process, a socket, another isolate): that never comes, and it says so.
void testInFakeTime(
  Object description,
  FutureOr<void> Function() body, {
  Object? skip,
}) => test(description, skip: skip, () {
  return IOOverrides.runWithIOOverrides(() => _run(body), InstantFiles());
});

final _setUps = <void Function()>[];

/// A [setUp] for [testInFakeTime] tests, run inside the test's fake time.
/// What an ordinary one makes belongs to the real clock, and a future it
/// finished there never reaches the test.
void setUpInFakeTime(void Function() body) => setUp(() => _setUps.add(body));

Future<void> _run(FutureOr<void> Function() body) async {
  final time = _time = FakeAsync();
  addTearDown(() => _time = null);
  final setUps = List.of(_setUps);
  _setUps.clear();
  var done = false;
  (Object, StackTrace)? failure;
  time.run((_) {
    Future.sync(() {
      for (final setUp in setUps) {
        setUp();
      }
      return body();
    }).then(
      (_) => done = true,
      onError: (Object e, StackTrace s) {
        failure = (e, s);
        done = true;
      },
    );
  });
  time.flushMicrotasks();
  while (!done && time.elapsed < const Duration(minutes: 10)) {
    // Dart's own finished futures (what `StreamSubscription.cancel` gives)
    // belong to no test's clock: their turn is a microtask out here. Never
    // more than that, or real work could finish in its own time.
    await null;
    time.elapse(const Duration(milliseconds: 1));
  }
  if (failure case (final e, final s)?) Error.throwWithStackTrace(e, s);
  if (!done) fail('Still waiting after 10 minutes of fake time');
}
