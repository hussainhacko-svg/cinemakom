import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // docs/DOWNLOADS.md §2 decision 16 (the owner, 2026-12-09): one download
  // at a time in 4 ranges on every platform.
  test('4 ranges on desktop and Android without the define', () {
    expect(downloadRanges, 4);
  });

  test('4 ranges on iOS too (§13.58)', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(downloadRanges, 4);
  });
}
