import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // docs/DOWNLOADS.md §2 decision 16 (the owner, 2026-12-09): one download
  // at a time in 4 ranges on patched platforms; iOS stays on 1 until
  // third_party/background_downloader/ios has the holding-queue and
  // parallel-download patches.
  test('4 ranges on desktop and Android without the define', () {
    expect(downloadRanges, 4);
  });

  test('1 range on iOS without the define', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(downloadRanges, 1);
  });
}
