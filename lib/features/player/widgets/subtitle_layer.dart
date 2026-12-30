import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../core/storage/preferences.dart';

/// Plain subtitles, drawn by Flutter (PLAYER.md §7.2): cream text with a
/// dark outline (no shadows, DESIGN.md §1) or in a dark box, IBM Plex Sans /
/// IBM Plex Sans Arabic. It sits at [position] and [lifted] moves it above
/// the controls. Styled tracks are drawn by libass instead, so [lines] is empty
/// for them.
class SubtitleLayer extends StatelessWidget {
  const SubtitleLayer({
    super.key,
    required this.lines,
    required this.lifted,
    this.scale = 1,
    this.liftedBy = 120,
    this.liftedWithin,
    this.direction,
    this.background = SubtitleBackground.outline,
    this.position = SubtitlePosition.normal,
    this.aspectRatio,
  });

  final ValueListenable<List<String>> lines;
  final bool lifted;

  /// The size setting: 1 is Medium (PLAYER.md §7.2).
  final double scale;

  /// How far above the bottom [lifted] puts the lines: clear of the
  /// controls (the TV's bottom controls are taller).
  final double liftedBy;

  /// The room the lifted lines have, as distances from the bottom: above
  /// the seek bar and under the play button. On a phone held sideways it's
  /// too little for [liftedBy], so they sit lower, where two lines fit.
  final ({double bottom, double top})? liftedWithin;

  /// The direction every line gets (the menu's Direction); `null` is each
  /// line's own, from its script.
  final TextDirection? direction;
  final SubtitleBackground background;
  final SubtitlePosition position;

  /// The picture's width over its height when all of it is shown; `null`
  /// when it covers the screen (Fill, Stretch) or isn't known yet.
  final double? aspectRatio;

  /// How much of the picture the box behind the lines hides.
  static const double boxOpacity = 0.8;

  /// 5% of the height of a 16:9 picture that fits [screen], so the text is
  /// the same part of the picture on a phone, a TV and any monitor, and a
  /// tall window (its picture is only as big as its width allows) doesn't
  /// get huge text. At least 16 in a small window.
  static double fontSizeFor(Size screen, double scale) =>
      math.max(math.min(screen.height, screen.width * 9 / 16) * 0.05, 16) *
      scale;

  /// How far above the bottom of [screen] the lines end. Low and Normal are
  /// 2% and 6% of the height of a 16:9 picture that fits it, so they look
  /// alike on every screen. High is a fifth of the picture up from its own
  /// bottom edge ([aspectRatio]), not from the black bar's: that clears two
  /// lines that are part of it.
  static double bottomFor(
    Size screen,
    SubtitlePosition position, {
    double? aspectRatio,
  }) {
    final height = math.min(screen.height, screen.width * 9 / 16);
    switch (position) {
      case SubtitlePosition.low:
        return math.max(height * 0.02, MarqueeSpace.s);
      case SubtitlePosition.normal:
        return math.max(height * 0.06, MarqueeSpace.xxxl);
      case SubtitlePosition.high:
        final picture = aspectRatio == null || aspectRatio <= 0
            ? screen.height
            : math.min(screen.height, screen.width / aspectRatio);
        return (screen.height - picture) / 2 + picture * 0.2;
    }
  }

  static const double _lineHeight = 1.3;

  /// The box's padding above and under the lines, in font sizes.
  static const double _boxPadding = 0.1;

  /// How far above the bottom the lines end while [lifted]. It's the same
  /// for one line and two, or they'd jump as the lines change.
  double _liftedBottom(double bottom, double textSize) {
    final lift = math.max(liftedBy, bottom);
    final room = liftedWithin;
    if (room == null) return lift;
    final twoLines = textSize * 2 * (_lineHeight + _boxPadding);
    final highest = room.top - MarqueeSpace.s - twoLines;
    return math.min(lift, math.max(highest, room.bottom));
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final fontSize = fontSizeFor(screen, scale);
    final bottom = bottomFor(screen, position, aspectRatio: aspectRatio);
    final box = background == SubtitleBackground.box;
    final base = MarqueeText.of(context).body.copyWith(
      fontSize: fontSize,
      height: _lineHeight,
      fontWeight: FontWeight.w500,
    );
    return IgnorePointer(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        padding: EdgeInsets.fromLTRB(
          MarqueeSpace.xxl,
          0,
          MarqueeSpace.xxl,
          lifted
              ? _liftedBottom(
                  bottom,
                  MediaQuery.textScalerOf(context).scale(fontSize),
                )
              : bottom,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ValueListenableBuilder<List<String>>(
            valueListenable: lines,
            builder: (context, lines, _) {
              if (lines.isEmpty) return const SizedBox.shrink();
              final text = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final line in lines)
                    _Line(
                      line,
                      style: base,
                      direction: direction,
                      outlined: !box,
                    ),
                ],
              );
              if (!box) return text;
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: context.palette.night.withValues(alpha: boxOpacity),
                  borderRadius: const BorderRadius.all(MarqueeRadius.thumb),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: fontSize * 0.4,
                    vertical: fontSize * _boxPadding,
                  ),
                  child: text,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(
    this.text, {
    required this.style,
    required this.outlined,
    this.direction,
  });

  final String text;
  final TextStyle style;
  final bool outlined;
  final TextDirection? direction;

  @override
  Widget build(BuildContext context) {
    final direction =
        this.direction ??
        (MarqueeText.hasArabic(text) ? TextDirection.rtl : TextDirection.ltr);
    final fill = Text(
      text,
      textAlign: TextAlign.center,
      textDirection: direction,
      style: style.copyWith(color: context.palette.cream),
    );
    if (!outlined) return fill;
    final outline = style.copyWith(
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (style.fontSize ?? 20) / 7
        ..strokeJoin = StrokeJoin.round
        ..color = context.palette.night,
    );
    return Stack(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          textDirection: direction,
          style: outline,
        ),
        fill,
      ],
    );
  }
}
