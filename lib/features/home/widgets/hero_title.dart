import 'package:material_ui/material_ui.dart';

/// How a hero title is set: a size, how many lines, and the width to wrap
/// at (narrower than the space, for balanced lines).
@immutable
class HeroTitleFit {
  const HeroTitleFit({
    required this.style,
    required this.maxLines,
    required this.width,
    required this.fits,
  });

  final TextStyle style;
  final int maxLines;
  final double width;

  /// False when even the smallest size needs an ellipsis.
  final bool fits;
}

/// The steps a hero title tries on a phone or tablet (the text under the
/// banner), biggest first: the share of the hero size and how many lines it
/// may take. Fewer lines win over a bigger size (they keep the hero short);
/// three lines are only for really long titles. Only a title that fits none
/// of them (a single absurdly long word) gets an ellipsis.
const heroTitleSteps = <(double, int)>[
  (1, 1),
  (0.85, 1),
  (0.72, 2),
  (0.6, 2),
  (0.5, 2),
  (0.5, 3),
  (0.42, 3),
];

/// Beside the banner (a wide window), every title is one size, set by the
/// layout, not by the title ([heroTitleSizeBeside]); a longer title takes
/// more lines, up to this many (docs/DESKTOP.md §8.9).
const heroTitleLinesBeside = 3;

/// Beside the banner, the size only gives way for a title that won't fit
/// [heroTitleLinesBeside] lines, and never below this share of it.
const heroTitleSmallestBeside = 0.7;

/// The title size beside a banner [bannerHeight] tall: a fixed share of it,
/// in whole pixels, so the title keeps the same weight next to the banner
/// at every window size.
double heroTitleSizeBeside(double bannerHeight) =>
    (bannerHeight * 0.22).floorToDouble();

/// Picks the biggest of [steps] at which [title] fits in [maxWidth] without
/// an ellipsis and without breaking a word in half, then balances
/// multi-line titles so the lines are about the same length. For the hero
/// on phones and tablets; beside the banner, [fitHeroTitleBeside].
///
/// [style] must be the style the text is really drawn with (the default
/// text style merged in), or the measure and the render disagree.
HeroTitleFit fitHeroTitle({
  required String title,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  required TextDirection textDirection,
}) {
  final m = _Measure(title, textScaler, textDirection);
  // A pixel to spare, so a measured fit never rounds into an ellipsis.
  final width = maxWidth - 1;
  final base = style.fontSize ?? 58;
  for (final (scale, lines) in heroTitleSteps) {
    final s = scale == 1 ? style : style.copyWith(fontSize: base * scale);
    if (!m.fits(s, lines, width)) continue;
    if (lines == 1) {
      return HeroTitleFit(style: s, maxLines: 1, width: maxWidth, fits: true);
    }
    if (!m.wordsWithin(s, width)) continue;
    return m.balanced(s, lines, width, maxWidth);
  }
  // Nothing fits: the smallest size with an ellipsis. Three lines, unless a
  // word is wider than the hero, which would break mid-word: then one.
  final (scale, lines) = heroTitleSteps.last;
  final s = style.copyWith(fontSize: base * scale);
  return HeroTitleFit(
    style: s,
    maxLines: m.wordsWithin(s, width) ? lines : 1,
    width: maxWidth,
    fits: false,
  );
}

/// Sets [title] beside the banner: at [style]'s size, whatever the title,
/// on as few lines as it needs (balanced), up to [heroTitleLinesBeside].
/// Only a title that doesn't fit that many lines is set smaller, just
/// enough to fit, down to [heroTitleSmallestBeside]; past that it ends in
/// "…". So the size never depends on how long a title is, only the lines
/// do (the owner, 2026-12-01: sizes that changed with the title looked
/// random).
HeroTitleFit fitHeroTitleBeside({
  required String title,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  required TextDirection textDirection,
}) {
  final m = _Measure(title, textScaler, textDirection);
  final width = maxWidth - 1;
  final size = style.fontSize ?? 58;
  const most = heroTitleLinesBeside;

  HeroTitleFit? at(TextStyle s) {
    if (!m.wordsWithin(s, width)) return null;
    for (var lines = 1; lines <= most; lines++) {
      if (!m.fits(s, lines, width)) continue;
      return lines == 1
          ? HeroTitleFit(style: s, maxLines: 1, width: maxWidth, fits: true)
          : m.balanced(s, lines, width, maxWidth);
    }
    return null;
  }

  if (at(style) case final fit?) return fit;
  // Too long for [most] lines: the biggest whole size that fits.
  final smallest = (size * heroTitleSmallestBeside).floorToDouble();
  for (var s = size - 1; s >= smallest; s--) {
    if (at(style.copyWith(fontSize: s)) case final fit?) return fit;
  }
  final s = style.copyWith(fontSize: smallest);
  return HeroTitleFit(
    style: s,
    maxLines: m.wordsWithin(s, width) ? most : 1,
    width: maxWidth,
    fits: false,
  );
}

/// Measures one title.
class _Measure {
  _Measure(this.title, this.textScaler, this.textDirection);

  final String title;
  final TextScaler textScaler;
  final TextDirection textDirection;

  bool fits(TextStyle s, int lines, double at) {
    final p = TextPainter(
      text: TextSpan(text: title, style: s),
      maxLines: lines,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout(maxWidth: at);
    final ok = !p.didExceedMaxLines;
    p.dispose();
    return ok;
  }

  /// Whether every word fits [width] by itself (none is broken in half).
  bool wordsWithin(TextStyle s, double width) {
    for (final word in title.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final p = TextPainter(
        text: TextSpan(text: word, style: s),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      final w = p.width;
      p.dispose();
      if (w > width) return false;
    }
    return true;
  }

  /// [lines] lines at [s], balanced: the narrowest width that still holds
  /// the title in that many lines, so they're about the same length.
  HeroTitleFit balanced(TextStyle s, int lines, double width, double max) {
    var lo = width / lines, hi = width;
    for (var i = 0; i < 12; i++) {
      final mid = (lo + hi) / 2;
      if (fits(s, lines, mid) && wordsWithin(s, mid)) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return HeroTitleFit(
      style: s,
      maxLines: lines,
      width: (hi + 1).clamp(0, max),
      fits: true,
    );
  }
}

/// The Home hero title, set by [fitHeroTitle], or [fitHeroTitleBeside] when
/// [beside] the banner. The fit is measured once per title, style and
/// width, not on every rebuild (the hero rebuilds all its titles whenever
/// the banner changes).
class HeroTitle extends StatefulWidget {
  const HeroTitle({
    super.key,
    required this.title,
    required this.style,
    this.beside = false,
  });

  final String title;

  /// Beside the banner, the size every title is set at.
  final TextStyle style;

  /// Beside the banner (a wide window): one size, the lines vary.
  final bool beside;

  @override
  State<HeroTitle> createState() => _HeroTitleState();
}

class _HeroTitleState extends State<HeroTitle> {
  Object? _key;
  HeroTitleFit? _fit;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = DefaultTextStyle.of(context).style.merge(widget.style);
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final key = (
        widget.title,
        style,
        box.maxWidth,
        scaler,
        direction,
        widget.beside,
      );
      if (key != _key) {
        _key = key;
        _fit = (widget.beside ? fitHeroTitleBeside : fitHeroTitle)(
          title: widget.title,
          style: style,
          maxWidth: box.maxWidth,
          textScaler: scaler,
          textDirection: direction,
        );
      }
      final fit = _fit!;
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: fit.width),
        child: Text(
          widget.title,
          maxLines: fit.maxLines,
          overflow: TextOverflow.ellipsis,
          style: fit.style,
        ),
      );
    },
  );
}
