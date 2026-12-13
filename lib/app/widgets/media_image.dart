import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_client.dart';
import '../../core/network/reachability_providers.dart';
import '../../core/storage/image_cache.dart';
import '../theme/marquee_colors.dart';
import 'bulb_loader.dart';

/// Whether [MediaImage] loads from the network. Widget tests turn it off.
final networkImagesProvider = Provider<bool>((ref) => true);

/// How many physical pixels a cropped image loses at each edge.
const _edgeTrim = 2.0;

/// A poster, cover or photo from the image host, with the shared request
/// headers, decoded at its displayed size (DESIGN.md §6) and cached on disk.
///
/// While loading, or when there is no image, it is a plain `booth` block:
/// no shimmer, no fade (no opacity animation over images).
class MediaImage extends ConsumerWidget {
  const MediaImage({
    super.key,
    required this.url,
    this.borderRadius = BorderRadius.zero,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fullSize = false,
  });

  final String? url;
  final BorderRadius borderRadius;
  final BoxFit fit;
  final Alignment alignment;

  /// Decoded at the image's own size, not the size on screen, so it can be
  /// zoomed (the poster viewer, DESIGN.md §8 Details). While it loads it
  /// shows a `BulbLoader` instead of the `booth` block. The viewer drops it
  /// from memory when it closes ([evictFullSize]).
  final bool fullSize;

  /// Drops [url]'s [fullSize] decode from Flutter's image cache: up to
  /// 24 MB for a 2000×3000 poster (docs/MEMORY.md).
  static void evictFullSize(String url) => CachedNetworkImageProvider(
    url,
    headers: ApiClient.defaultHeaders,
    cacheManager: appImageCache,
  ).evict();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = this.url;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.booth,
        borderRadius: borderRadius,
      ),
    );
    if (url == null || !ref.watch(networkImagesProvider)) {
      return SizedBox.expand(child: placeholder);
    }
    // One that failed for lack of a connection loads once Cinemana is back
    final key = ValueKey(ref.watch(reachProvider.select((r) => r.returns)));
    if (fullSize) {
      return CachedNetworkImage(
        key: key,
        imageUrl: url,
        httpHeaders: ApiClient.defaultHeaders,
        cacheManager: appImageCache,
        fit: fit,
        alignment: alignment,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => const Center(child: BulbLoader()),
        errorWidget: (_, _, _) => placeholder,
      );
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final bounded = box.hasBoundedWidth && box.hasBoundedHeight;
        // Some of the host's covers have a white column at each edge
        // (Tenet's, 1 px of 3881). Shrunk to the screen it blends into a
        // grey line, so a cropped image is drawn [_edgeTrim] physical
        // pixels bigger on every side and clipped: no one can see the
        // sliver it loses.
        final trim = fit == BoxFit.cover && bounded ? _edgeTrim / dpr : 0.0;
        final width = box.hasBoundedWidth ? box.maxWidth + 2 * trim : null;
        final height = box.hasBoundedHeight ? box.maxHeight + 2 * trim : null;
        Widget image = CachedNetworkImage(
          key: key,
          imageUrl: url,
          httpHeaders: ApiClient.defaultHeaders,
          cacheManager: appImageCache,
          // Decode at the size on screen, never at the source size: a
          // detail poster can be 2000×3000.
          memCacheWidth: width == null ? null : (width * dpr).round(),
          fit: fit,
          alignment: alignment,
          width: width,
          height: height,
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          placeholder: (_, _) => placeholder,
          errorWidget: (_, _, _) => placeholder,
        );
        if (trim > 0) {
          image = OverflowBox(maxWidth: width, maxHeight: height, child: image);
        }
        if (borderRadius != BorderRadius.zero) {
          return ClipRRect(borderRadius: borderRadius, child: image);
        }
        return trim > 0 ? ClipRect(child: image) : image;
      },
    );
  }
}
