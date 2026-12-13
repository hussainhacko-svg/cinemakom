import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/media_item.dart';
import '../../features/details/title_menu.dart';
import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import 'context_menu.dart';
import 'media_image.dart';
import 'media_text.dart';
import 'pressable.dart';

/// Height of the two text lines under a poster.
const double posterTextHeight = 44;

/// A 2:3 poster with the title (one line) and "year · genre" under it
/// (DESIGN.md §5). It is a single focusable button; the focus ring is
/// `bulb` so keyboard users on desktop can see where they are, and a mouse
/// hover draws a `velvetStrong` ring and a `bulb` title (docs/DESKTOP.md §4).
/// On desktop a right-click offers [titleMenu] (§5.7).
class PosterCard extends ConsumerStatefulWidget {
  const PosterCard({
    super.key,
    required this.item,
    required this.onTap,
    this.note,
    this.meta,
    this.menu,
    this.onLongPress,
  });

  final MediaItem item;
  final VoidCallback onTap;

  /// Shown in `bulb` instead of "year · genre" ("3 new episodes").
  final String? note;

  /// Under the title, instead of "year · genre".
  final String? meta;

  /// A right-click, instead of [titleMenu].
  final FutureOr<List<ContextMenuItem>> Function()? menu;

  /// A long press, and a right-click on a phone.
  final VoidCallback? onLongPress;

  /// The card's height for a given width. With a bigger font ([scaler],
  /// the user's text size) the two lines get the room they grow by: at
  /// Android's "Large" (1.3×) they overflowed the fixed 44 dp by 3.
  static double heightFor(
    double width, [
    TextScaler scaler = TextScaler.noScaling,
  ]) {
    // The title (label: 14 at 1.2) and "year · genre" (11 at 1.35).
    final grow = (scaler.scale(14) - 14) * 1.2 + (scaler.scale(11) - 11) * 1.35;
    return width * 1.5 +
        posterTextHeight +
        (grow > 0 ? grow.ceilToDouble() : 0);
  }

  @override
  ConsumerState<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends ConsumerState<PosterCard> {
  static const _radius = BorderRadius.all(MarqueeRadius.poster);

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final item = widget.item;
    final title = context.titleOf(item);
    final note = widget.note;
    final meta = note ?? widget.meta ?? context.cardMeta(item);
    final duration = stateDuration(context);
    return Pressable(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onSecondaryTap: widget.onLongPress,
      menu:
          widget.menu ??
          () => titleMenu(context, ref, item, onOpen: widget.onTap),
      label: meta.isEmpty ? title : '$title, $meta',
      borderRadius: _radius,
      builder: (context, s) {
        // The keyboard's ring wins; the mouse's never looks like it
        // (docs/DESKTOP.md §4).
        final palette = context.palette;
        final ring = s.focused
            ? palette.bulb
            : s.pressed
            ? palette.dust
            : s.hovered
            ? palette.velvetStrong
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOut,
                foregroundDecoration: BoxDecoration(
                  borderRadius: _radius,
                  border: Border.all(
                    color: ring ?? palette.velvetStrong.withAlpha(0),
                    width: 2,
                  ),
                ),
                child: MediaImage(url: item.posterUrl, borderRadius: _radius),
              ),
            ),
            const SizedBox(height: 6),
            AnimatedDefaultTextStyle(
              duration: duration,
              curve: Curves.easeOut,
              style: s.hovered
                  ? text.label.copyWith(color: palette.bulb)
                  : text.label,
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.caption.copyWith(
                fontSize: 11,
                color: note == null ? null : palette.bulb,
              ),
            ),
          ],
        );
      },
    );
  }
}
