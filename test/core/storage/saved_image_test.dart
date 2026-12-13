import 'dart:io';

import 'package:cinemakom/core/platform/app_dirs.dart';
import 'package:cinemakom/core/storage/image_cache.dart';
import 'package:cinemakom/core/storage/saved_posters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A download's poster, shown without Cinemana once the image cache has
/// lost it (docs/OFFLINE.md §4.8).
void main() {
  test('the image cache takes a saved poster before the network', () async {
    final dir = Directory.systemTemp.createTempSync('saved-image');
    AppDirs.debugCurrent = AppDirs(
      data: dir.path,
      cache: p.join(dir.path, 'cache'),
      state: dir.path,
      videos: dir.path,
    );
    final posters = SavedPosters(() async => p.join(dir.path, 'posters'));
    await posters.save(
      'https://img.invalid/p.jpg',
      (_, path) async => File(path).writeAsString('picture'),
    );
    savedImage = posters.find;
    imagesAway = () => true;
    addTearDown(() async {
      savedImage = null;
      imagesAway = null;
      await debugResetImageCache();
      AppDirs.debugCurrent = null;
      dir.deleteSync(recursive: true);
    });

    final file = await appImageCache.getSingleFile('https://img.invalid/p.jpg');
    expect(await file.readAsString(), 'picture');
    await expectLater(
      appImageCache.getSingleFile('https://img.invalid/other.jpg'),
      throwsA(isA<SocketException>()),
    );
  });
}
