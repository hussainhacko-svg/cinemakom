import 'dart:async';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/network/reachability.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// docs/OFFLINE.md §4.1: whether Cinemana can be reached is what Cinemana
/// says, and the app keeps asking while it can't.
void main() {
  late bool? answers; // null: silence, as on mobile data
  late int checks;
  late StreamController<SystemNetwork> system;

  const wifi = SystemNetwork(online: true, id: 'wifi');
  const mobile = SystemNetwork(online: true, id: 'mobile');
  const none = SystemNetwork(online: false);

  Reachability make() => Reachability(
    check: (limit) {
      checks++;
      final now = answers;
      return now == null ? Completer<bool>().future : Future.value(now);
    },
    networks: () => system.stream,
  );

  setUp(() {
    answers = true;
    checks = 0;
    system = StreamController<SystemNetwork>.broadcast(sync: true);
  });

  void run(void Function(FakeAsync async, Reachability r) body) =>
      fakeAsync((async) {
        final r = make();
        body(async, r);
        r.dispose();
        async.flushMicrotasks();
      });

  void start(FakeAsync async, Reachability r, SystemNetwork network) {
    r.start();
    system.add(network);
    async.flushMicrotasks();
  }

  test('an answer: reachable', () {
    run((async, r) {
      expect(r.value.state, ReachState.unknown);
      start(async, r, wifi);
      expect(r.value, const Reach(ReachState.reachable));
      async.elapse(const Duration(hours: 1));
      expect(checks, 1, reason: 'nothing to ask again about');
    });
  });

  test('silence on a working network: unreachable after 4 s', () {
    run((async, r) {
      answers = null;
      start(async, r, mobile);
      async.elapse(const Duration(milliseconds: 3900));
      expect(r.value.state, ReachState.unknown);
      async.elapse(const Duration(milliseconds: 200));
      expect(r.value.state, ReachState.unreachable);
    });
  });

  test('no network: known at once', () {
    run((async, r) {
      answers = false;
      start(async, r, none);
      expect(r.value.state, ReachState.noNetwork);
    });
  });

  test('names that do not resolve yet get another try', () {
    run((async, r) {
      answers = false;
      start(async, r, wifi);
      async.elapse(const Duration(milliseconds: 600));
      expect(r.value.state, ReachState.unknown);
      answers = true;
      async.elapse(const Duration(milliseconds: 600));
      expect(r.value.state, ReachState.reachable);
    });
  });

  test('a request answered during a failing check outweighs it', () {
    run((async, r) {
      answers = null;
      start(async, r, wifi);
      async.elapse(const Duration(seconds: 2));
      r.answered();
      expect(r.value.state, ReachState.reachable);
      async.elapse(const Duration(seconds: 10));
      expect(r.value.state, ReachState.reachable);
    });
  });

  test('while away it asks after 5, 10, 20, 40, then every 60 s', () {
    run((async, r) {
      answers = false;
      start(async, r, none);
      final at = <int>[];
      var seen = checks;
      for (var s = 1; s <= 200; s++) {
        async.elapse(const Duration(seconds: 1));
        if (checks > seen) at.add(s);
        seen = checks;
      }
      expect(at, [5, 15, 35, 75, 135, 195]);
      expect(
        EventLog.instance.recent.where((e) => e.message.contains('Cinemana')),
        hasLength(1),
        reason: 'the change is logged, not each check',
      );
    });
  });

  test('never in the background; at once in front again', () {
    run((async, r) {
      answers = false;
      start(async, r, none);
      r.setInFront(false);
      final before = checks;
      async.elapse(const Duration(hours: 2));
      expect(checks, before);
      answers = true;
      r.setInFront(true);
      async.flushMicrotasks();
      expect(r.value.state, ReachState.reachable);
      expect(r.value.returns, 1);
    });
  });

  test('from mobile data to Wi-Fi: back at once, without a check due', () {
    run((async, r) {
      answers = null;
      start(async, r, mobile);
      async.elapse(const Duration(minutes: 10));
      expect(r.value.state, ReachState.unreachable);
      answers = true;
      system.add(wifi);
      async.flushMicrotasks();
      expect(
        r.value,
        const Reach(ReachState.reachable, network: 1, returns: 1),
      );
    });
  });

  test('a network that changes during a check: its answer is dropped', () {
    run((async, r) {
      answers = null;
      start(async, r, mobile);
      async.elapse(const Duration(seconds: 3));
      answers = true;
      system.add(wifi);
      async.flushMicrotasks();
      expect(r.value.state, ReachState.reachable);
    });
  });

  test('a failed request only makes it look', () {
    run((async, r) {
      start(async, r, wifi);
      r.suspect();
      async.flushMicrotasks();
      expect(checks, 2);
      expect(r.value.state, ReachState.reachable);
      answers = null;
      r
        ..suspect()
        ..suspect();
      async.elapse(const Duration(seconds: 5));
      expect(checks, 3);
      expect(r.value.state, ReachState.unreachable);
    });
  });

  test('before start it does nothing', () {
    run((async, r) {
      r
        ..suspect()
        ..answered();
      unawaited(r.checkNow());
      async.elapse(const Duration(minutes: 5));
      expect(checks, 0);
      expect(r.value.state, ReachState.unknown);
    });
  });

  test('a repeated check is not one to wait for, until someone asks', () {
    run((async, r) {
      answers = null;
      start(async, r, mobile);
      expect(r.checking, isNotNull, reason: 'the first one');
      async.elapse(const Duration(seconds: 4));
      expect(r.value.state, ReachState.unreachable);
      async.elapse(const Duration(seconds: 6));
      expect(checks, 2, reason: 'the repeated one is going on');
      expect(r.checking, isNull);
      unawaited(r.checkNow());
      expect(r.checking, isNotNull);
      expect(checks, 2, reason: 'it joined it');
      async.elapse(const Duration(seconds: 4));
      expect(r.checking, isNull);
    });
  });
}
