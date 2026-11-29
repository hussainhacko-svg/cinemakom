import 'package:flutter/painting.dart';

import 'platform_info.dart';

/// Phones keep 80 MB of decoded images (Flutter's default is 100). A decoded
/// image costs a phone ~2.6× its size in graphics memory, and on the owner's
/// phone 80 MB held ~60 MB less than 100 after browsing, with Home, frame
/// times and the return to a page the same; scrolling back up a deep genre
/// grid decodes a few more posters again (from disk). The owner chose it
/// over 60 MB (docs/MEMORY.md M2, fix 5, 2026-11-30). TVs size their own
/// cache (`TvArtwork.sizeCache`); desktop keeps Flutter's default.
const phoneImageCacheBytes = 80 << 20;

/// Sets the image cache's size for this device. Call once, after
/// [initPlatformInfo].
void sizeImageCache() {
  if (isAndroid && !useTvUi) {
    PaintingBinding.instance.imageCache.maximumSizeBytes = phoneImageCacheBytes;
  }
}
