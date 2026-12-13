import 'dart:io';

import 'package:cinemakom/core/platform/storage_space.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// `freeBytes` on desktop reads the disk itself (docs/DOWNLOADS.md §13.23:
/// Linux and Windows had no free-space check at all). The tests run on
/// Linux (CI also on Windows), so they compare it with what the system says.
void main() {
  setUp(
    () => debugDefaultTargetPlatformOverride = Platform.isWindows
        ? TargetPlatform.windows
        : Platform.isMacOS
        ? TargetPlatform.macOS
        : TargetPlatform.linux,
  );
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('the free bytes of a folder, as the system counts them', () async {
    final dir = Directory.systemTemp.path;
    final free = await freeBytes(dir);
    expect(free, isNotNull);
    expect(free, greaterThan(0));
    if (Platform.isLinux) {
      final df = await Process.run('df', ['-B1', '--output=avail', dir]);
      final avail = int.parse(
        (df.stdout as String).trim().split('\n').last.trim(),
      );
      // The disk may change a little between the two reads.
      expect((free! - avail).abs(), lessThan(512 << 20));
    } else if (Platform.isMacOS) {
      final df = await Process.run('df', ['-k', dir]);
      final parts = (df.stdout as String)
          .trim()
          .split('\n')
          .last
          .trim()
          .split(RegExp(r'\s+'));
      final avail = int.parse(parts[3]) * 1024;
      expect((free! - avail).abs(), lessThan(512 << 20));
    }
  });

  test('a folder not made yet counts its nearest parent', () async {
    final base = Directory.systemTemp.path;
    final deeper = [base, 'not', 'made', 'yet'].join(Platform.pathSeparator);
    final below = await freeBytes(deeper);
    expect(below, isNotNull);
    // Other tests write to the same disk between the two reads.
    expect((below! - (await freeBytes(base))!).abs(), lessThan(512 << 20));
  }, skip: Platform.isLinux || Platform.isWindows || Platform.isMacOS
      ? false
      : 'desktop only');
}
