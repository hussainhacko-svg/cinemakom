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
}) => EdgeInsetsDirectional.only(
  start: gutter,
  end: math.max(gutter, width - gutter - max),
);

/// Gives [builder] the [readingInsets] for the width it gets. Put it around
/// the scroll view and pad the content with them: the scroll view stays as
/// wide as the window, so the wheel scrolls it anywhere, not only over the
/// capped part.
class ReadingWidth extends StatelessWidget {
  const ReadingWidth({
    super.key,
    required this.gutter,
    required this.builder,
    this.max = MarqueeSpace.readingWidth,
  });

  final double gutter;
  final double max;
  final Widget Function(BuildContext context, EdgeInsetsDirectional insets)
  builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        builder(context, readingInsets(box.maxWidth, gutter, max: max)),
  );
}
