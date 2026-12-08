import 'package:cinemakom/core/platform/platform_info.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:flutter_test/flutter_test.dart' hide isLinux;

void main() {
  // docs/DOWNLOADS.md §13.12: ranges where F4 proved their recovery (Linux),
  // one connection elsewhere until the phone and Windows ran its checks.
  test('4 ranges on Linux, 1 elsewhere, without the define', () {
    expect(downloadRanges, isLinux ? 4 : 1);
  });
}
