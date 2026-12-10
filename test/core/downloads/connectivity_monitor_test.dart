import 'dart:async';

import 'package:cinemakom/core/downloads/connectivity_monitor.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Desktop's network watch (docs/DOWNLOADS.md §13.23, fault 3): a default
/// route means online. The tables are the real ones of this PC and the
/// laptop (2026-12-10).
void main() {
  const header =
      'Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\n';
  const wifi =
      '${header}wlp0s20f3\t00000000\t0100A8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0\n'
      'wlp0s20f3\t0000A8C0\t00000000\t0001\t0\t0\t600\t00FFFFFF\t0\t0\t0\n';
  const cableAndDocker =
      '${header}enp8s0\t00000000\t0100A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n'
      'docker0\t000011AC\t00000000\t0001\t0\t0\t0\t0000FFFF\t0\t0\t0\n';
  const dockerOnly =
      '${header}docker0\t000011AC\t00000000\t0001\t0\t0\t0\t0000FFFF\t0\t0\t0\n';
  // IPv6's built-in unreachable default, on lo (flags 0x00200200: reject).
  const v6Unreachable =
      '00000000000000000000000000000000 00 00000000000000000000000000000000 00 '
      '00000000000000000000000000000000 ffffffff 00000001 00000000 00200200       lo\n';
  const v6Default =
      '00000000000000000000000000000000 00 00000000000000000000000000000000 00 '
      'fe800000000000000000000000000001 00000400 00000001 00000000 00450003 wlp0s20f3\n';

  group('hasDefaultRoute', () {
    test('Wi-Fi or a cable with a gateway is online', () {
      expect(hasDefaultRoute(wifi, v6Unreachable), isTrue);
      expect(hasDefaultRoute(cableAndDocker, v6Unreachable), isTrue);
    });

    test('Wi-Fi off: only the header (or a local bridge) is offline', () {
      expect(hasDefaultRoute(header, v6Unreachable), isFalse);
      expect(hasDefaultRoute(dockerOnly, v6Unreachable), isFalse);
      expect(hasDefaultRoute('', ''), isFalse);
    });

    test('an IPv6 default route on a real interface is online', () {
      expect(hasDefaultRoute(header, v6Unreachable + v6Default), isTrue);
    });
  });

  group('the desktop poller', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.linux);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('answers at once, then each change only', () {
      fakeAsync((async) {
        var route = true;
        final seen = <bool>[];
        final monitor = PlatformConnectivityMonitor(hasRoute: () => route);
        final sub = monitor.onChanged.listen(seen.add);
        async.flushMicrotasks();
        expect(seen, [true]);
        async.elapse(const Duration(seconds: 10));
        expect(seen, [true]);
        route = false;
        async.elapse(const Duration(seconds: 2));
        expect(seen, [true, false]);
        async.elapse(const Duration(minutes: 20));
        expect(seen, [true, false]);
        route = true;
        async.elapse(const Duration(seconds: 2));
        expect(seen, [true, false, true]);
        unawaited(sub.cancel());
        async.elapse(const Duration(seconds: 10));
        expect(async.periodicTimerCount, 0);
      });
    });

    test('a table it cannot read never stops downloads', () {
      fakeAsync((async) {
        final seen = <bool>[];
        PlatformConnectivityMonitor(
          hasRoute: () => throw const FormatException('no'),
        ).onChanged.listen(seen.add);
        async.elapse(const Duration(seconds: 5));
        expect(seen, [true]);
      });
    });
  });
}
