import 'package:cinemakom/core/platform/image_memory.dart';
import 'package:cinemakom/core/platform/platform_info.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = PaintingBinding.instance.imageCache;
  const flutterDefault = 100 << 20;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    debugIsTvOverride = null;
    cache.maximumSizeBytes = flutterDefault;
  });

  test('a phone keeps 80 MB of decoded images', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    debugIsTvOverride = false;
    sizeImageCache();
    expect(cache.maximumSizeBytes, phoneImageCacheBytes);
    expect(phoneImageCacheBytes, 80 << 20);
  });

  test('a TV and desktop keep theirs', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    debugIsTvOverride = true;
    sizeImageCache();
    expect(cache.maximumSizeBytes, flutterDefault);

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    debugIsTvOverride = false;
    sizeImageCache();
    expect(cache.maximumSizeBytes, flutterDefault);
  });
}
