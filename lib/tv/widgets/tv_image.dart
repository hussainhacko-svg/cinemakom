import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/marquee_colors.dart';
import '../../app/widgets/media_image.dart';
import '../../core/network/api_client.dart';
import '../../core/network/reachability_providers.dart';
import '../../core/storage/image_cache.dart';
import '../focus/tv_reveal.dart';
import '../theme/tv_space.dart';

/// When scrolling has stopped, so cards on screen can swap their thumbnail
/// for the original (docs/TV.md §9.1, Loading). Fed by [onScroll] at the
/// app root.
abstract final class TvArtwork {
  static final settled = ValueNotifier<bool>(true);
  static Timer? _timer;

  /// How long scrolling must have stopped.
  static const settle = Duration(milliseconds: 250);

  static bool onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification || n is ScrollUpdateNotification) {
      _timer?.cancel();
      settled.value = false;
    } else if (n is ScrollEndNotification) {
      _timer?.cancel();
      _timer = Timer(settle, () => settled.value = true);
    }
    return false;
  }

  /// The image cache for TV artwork, sized from the measured pixel ratio
  /// (§9.1, Memory): 100 MB at 2×, 250 MB at 4×. At 2× each MB of cache
  /// costs the TCL ~3–4 MB of RSS, and 100 holds ~150–190 MB less than
  /// 150 did with no cost measured (docs/MEMORY.md, finding 19); 4× is
  /// unmeasured.
  static void sizeCache(double devicePixelRatio) {
    PaintingBinding.instance.imageCache.maximumSizeBytes =
        debugCacheBytes ?? (devicePixelRatio >= 3 ? 250 : 100) << 20;
  }

  /// Another size for [sizeCache], for the memory test's images scenario,
  /// which compares caps in one install (docs/MEMORY.md M2, fix 5).
  static int? debugCacheBytes;

  /// How long a card that appeared while an arrow was held waits before it
  /// loads anyway, so a slow hold still shows posters (docs/MEMORY.md M2,
  /// items 7 and 8). Zero turns the wait off. Measured on the TCL (a first
  /// visit to a genre held Down): 300 ms saved nothing, as a held grid keeps
  /// a card built longer than that; 1 s cut its loads 739–796 → 102 and the
  /// peak RSS ~700 → ~620 MB; 600 ms (with [offScreenWait] and 20 downloads
  /// at once) kept that saving and showed the posters sooner.
  static Duration holdWait = const Duration(milliseconds: 600);

  /// When a held arrow comes up, the waiting cards on screen load at once
  /// and the ones built just off screen this much later, so what the user
  /// sees comes first (docs/MEMORY.md M2, item 8). Zero: all at once.
  static Duration offScreenWait = const Duration(milliseconds: 250);
}

/// A TV poster, cover or photo, sharp on a 4K panel (docs/TV.md §9.1):
/// - [url] (the 293 px thumbnail) shows at once; once scrolling has stopped
///   [hdUrl] (the original upload) takes its place, with no fade and no
///   layout shift;
/// - decoded at the size it reaches on screen in real pixels: × the
///   measured pixel ratio, × 1.08 when it's a card that grows on focus
///   ([grows]), never more;
/// - scaled with `FilterQuality.medium`, so a large original and the grow
///   stay smooth.
/// A plain `booth` block while loading or without an image (no shimmer).
class TvImage extends ConsumerStatefulWidget {
  const TvImage({
    super.key,
    required this.url,
    this.hdUrl,
    this.radius = 0,
    this.grows = false,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String? url;
  final String? hdUrl;
  final double radius;
  final bool grows;
  final BoxFit fit;
  final Alignment alignment;

  @override
  ConsumerState<TvImage> createState() => _TvImageState();
}

class _TvImageState extends ConsumerState<TvImage> {
  bool _hd = TvArtwork.settled.value;

  /// False while this card waits to load: it appeared while an arrow was
  /// held, so the key may only be passing over it. Holding Down through a
  /// grid otherwise starts a load for every card passed, and nothing cancels
  /// them: 1,252 at once on the TCL, RSS 1 GB (docs/MEMORY.md finding 20).
  /// It loads when the key comes up or after [TvArtwork.holdWait]; what is
  /// already decoded shows at once.
  bool _load = !TvReveal.held.value || TvArtwork.holdWait == Duration.zero;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (!_hd) TvArtwork.settled.addListener(_settled);
    if (!_load) {
      TvReveal.held.addListener(_released);
      _wait = Timer(TvArtwork.holdWait, _start);
    }
  }

  void _released() {
    if (TvReveal.held.value) return;
    TvReveal.held.removeListener(_released);
    if (TvArtwork.offScreenWait == Duration.zero || _onScreen()) {
      _start();
    } else {
      _wait?.cancel();
      _wait = Timer(TvArtwork.offScreenWait, _start);
    }
  }

  /// Whether any of this card is inside the screen (not just built in the
  /// list's margin around it).
  bool _onScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return true;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(context));
  }

  void _start() {
    TvReveal.held.removeListener(_released);
    _wait?.cancel();
    if (mounted && !_load) setState(() => _load = true);
  }

  void _settled() {
    if (!TvArtwork.settled.value || !mounted) return;
    TvArtwork.settled.removeListener(_settled);
    setState(() => _hd = true);
  }

  @override
  void dispose() {
    TvArtwork.settled.removeListener(_settled);
    TvReveal.held.removeListener(_released);
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.radius);
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.booth,
        borderRadius: radius,
      ),
    );
    final thumb = widget.url ?? widget.hdUrl;
    if (thumb == null || !ref.watch(networkImagesProvider)) {
      return SizedBox.expand(child: placeholder);
    }
    final ratio = MediaQuery.devicePixelRatioOf(context);
    // One that failed for lack of a connection loads once Cinemana is back
    final back = ref.watch(reachProvider.select((r) => r.returns));
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.hasBoundedWidth
            ? (box.maxWidth *
                      ratio *
                      (widget.grows ? TvFocusStyle.cardScale : 1))
                  .ceil()
            : null;
        Widget image(String url, Widget Function() waiting) =>
            CachedNetworkImage(
              key: ValueKey(back),
              imageUrl: url,
              httpHeaders: ApiClient.defaultHeaders,
              cacheManager: appImageCache,
              memCacheWidth: width,
              fit: widget.fit,
              alignment: widget.alignment,
              filterQuality: FilterQuality.medium,
              width: box.hasBoundedWidth ? box.maxWidth : null,
              height: box.hasBoundedHeight ? box.maxHeight : null,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              placeholder: (_, _) => waiting(),
              errorWidget: (_, _, _) => waiting(),
            );
        if (!_load && !_decoded(thumb, width)) return placeholder;
        final low = image(thumb, () => placeholder);
        final hd = widget.hdUrl;
        final shown = _hd && hd != null && hd != thumb
            ? image(hd, () => low)
            : low;
        return ClipRRect(borderRadius: radius, child: shown);
      },
    );
  }
}

/// Whether [url] at [width] is already decoded, or loading, in Flutter's
/// image cache, under the key `CachedNetworkImage` gives it (a
/// `ResizeImage` of its provider, whose keys come synchronously).
bool _decoded(String url, int? width) {
  final provider = ResizeImage.resizeIfNeeded(
    width,
    null,
    CachedNetworkImageProvider(url, cacheManager: appImageCache),
  );
  Object? key;
  provider.obtainKey(ImageConfiguration.empty).then((k) => key = k);
  final found = key;
  return found != null &&
      PaintingBinding.instance.imageCache.statusForKey(found).tracked;
}
