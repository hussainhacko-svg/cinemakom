import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/marquee_colors.dart';

/// The horizontal padding that keeps a list at most [max] wide, at the
/// start edge, inside [width] (docs/DESKTOP.md §5.5): the [gutter] at the
/// start, and at least the gutter at the end.
EdgeInsetsDirectional readingInsets(
  double width,
  double gutter, {
  double max = MarqueeSpace.readingWidth,
  bool centered = false,
}) {
  if (centered) {
    // At least the gutter on each side; the rest split evenly.
    final side = math.max(gutter, (width - max) / 2);
    return EdgeInsetsDirectional.only(start: side, end: side);
  }
  return EdgeInsetsDirectional.only(
    start: gutter,
    end: math.max(gutter, width - gutter - max),
  );
}

/// Gives [builder] the [readingInsets] for the width it gets. Put it around
/// the scroll view and pad the content with them: the scroll view stays as
/// wide as the window, so the wheel scrolls it anywhere, not only over the
/// capped part. [centered] puts the capped part in the middle instead of at
/// the start (Settings, DESIGN.md §8).
class ReadingWidth extends StatelessWidget {
  const ReadingWidth({
    super.key,
    required this.gutter,
    required this.builder,
    this.max = MarqueeSpace.readingWidth,
    this.centered = false,
  });

  final double gutter;
  final double max;
  final bool centered;
  final Widget Function(BuildContext context, EdgeInsetsDirectional insets)
  builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => builder(
      context,
      readingInsets(box.maxWidth, gutter, max: max, centered: centered),
    ),
  );
}
