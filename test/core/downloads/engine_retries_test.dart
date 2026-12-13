import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_test/flutter_test.dart';

// Patch AE of our engine (docs/DOWNLOADS.md §13.46); the Kotlin copy has the
// same test, RetriesAfterProgressTest.
void main() {
  DownloadTask task(int remaining) =>
      DownloadTask(url: 'https://example.com/a.mp4', retries: 10)
        ..retriesRemaining = remaining;

  test('a download that moved on since its last failure gets every try back, '
      'however many drops there are', () {
    final t = task(10);
    var last = 0.0;
    for (var cut = 1; cut <= 20; cut++) {
      final progress = cut * 0.04;
      t.retriesRemaining = retriesAfterProgress(t, progress, last);
      expect(t.retriesRemaining, 10);
      last = progress;
      t.decreaseRetriesRemaining();
    }
  });

  test('no progress, or a start over, keeps counting down', () {
    expect(retriesAfterProgress(task(6), 0.4, 0.4), 6);
    expect(retriesAfterProgress(task(6), 0.1, 0.4), 6);
  });

  test('none left stays none', () {
    expect(retriesAfterProgress(task(0), 0.5, 0.4), 0);
  });
}
