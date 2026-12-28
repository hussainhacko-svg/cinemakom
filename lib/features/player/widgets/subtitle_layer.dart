import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';

/// Plain subtitles, drawn by Flutter (PLAYER.md §7.2): cream text with a
/// dark outline (no shadows, DESIGN.md §1), IBM Plex Sans / IBM Plex Sans
/// Arabic. It sits near the bottom and [lifted] moves it above the
/// controls. Styled tracks are drawn by libass instead, so [lines] is empty
/// for them.
class SubtitleLayer extends StatelessWidget {
  const SubtitleLayer({
    super.key,
    required this.lines,
    required this.lifted,
    this.scale = 1,
    this.liftedBy = 120,
    this.direction,
  });

  final ValueListenable<List<String>> lines;
  final bool lifted;

  /// The size setting: 1 is Medium (PLAYER.md §7.2).
  final double scale;

  /// How far above the bottom [lifted] puts the lines: clear of the
  /// controls (the TV's bottom controls are taller).
  final double liftedBy;

  /// The direction every line gets (the menu's Direction); `null` is each
  /// line's own, from its script.
  final TextDirection? direction;

  /// 5% of the height of a 16:9 picture that fits [screen], so the text is
  /// the same part of the picture on a phone, a TV and any monitor, and a
  /// tall window (its picture is only as big as its width allows) doesn't
  /// get huge text. At least 16 in a small window.
  static double fontSizeFor(Size screen, double scale) =>
      math.max(math.min(screen.height, screen.width * 9 / 16) * 0.05, 16) *
      scale;

  @override
  Widget build(BuildContext context) {
    final fontSize = fontSizeFor(MediaQuery.sizeOf(context), scale);
    final base = MarqueeText.of(context).body
        .copyWith(fontSize: fontSize, height: 1.3, fontWeight: FontWeight.w500);
    return IgnorePointer(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        padding: EdgeInsets.fromLTRB(
          MarqueeSpace.xxl,
          0,
          MarqueeSpace.xxl,
          lifted ? liftedBy : MarqueeSpace.xxxl,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ValueListenableBuilder<List<String>>(
            valueListenable: lines,
            builder: (context, lines, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final line in lines)
                  _Line(line, style: base, direction: direction),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, {required this.style, this.direction});

  final String text;
  final TextStyle style;
  final TextDirection? direction;

  @override
  Widget build(BuildContext context) {
    final direction =
        this.direction ??
        (MarqueeText.hasArabic(text) ? TextDirection.rtl : TextDirection.ltr);
    final outline = style.copyWith(
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (style.fontSize ?? 20) / 7
        ..strokeJoin = StrokeJoin.round
        ..color = MarqueeColors.night,
    );
    return Stack(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          textDirection: direction,
          style: outline,
        ),
        Text(
          text,
          textAlign: TextAlign.center,
          textDirection: direction,
          style: style.copyWith(color: MarqueeColors.cream),
        ),
      ],
    );
  }
}
