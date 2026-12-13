import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/storage/preferences.dart' show AppThemeProfile;

/// A complete dark cinema colour palette (docs/DESIGN.md §1).
///
/// Widgets read the active palette via `context.palette` (or
/// `MarqueePalette.of(context)`) so switching between [marquee], [bordeaux] and
/// [tigris] updates every screen live across mobile, desktop, Android TV, and Apple TV.
@immutable
class MarqueePalette extends ThemeExtension<MarqueePalette> {
  const MarqueePalette({
    required this.night,
    required this.screen,
    required this.booth,
    required this.boothRaised,
    required this.navBar,
    required this.velvet,
    required this.velvetStrong,
    required this.cream,
    required this.creamSoft,
    required this.dust,
    required this.dustDim,
    required this.bulb,
    required this.bulbFill,
    required this.bulbBright,
    required this.bulbDeep,
    required this.bulbGlow,
    required this.bulbEdge,
    required this.glassTint,
    required this.glassPill,
    required this.rimLight,
    required this.onBulb,
    required this.ember,
  });

  /// App background.
  final Color night;

  /// Player backdrop behind the video (true black for OLED letterbox bars).
  final Color screen;

  /// Surfaces: panels, sheets, cards, search field.
  final Color booth;

  /// Selected or hovered rows, pressed surfaces, active nav pill.
  final Color boothRaised;

  /// Material's low surface (`surfaceContainerLow`). It was the bottom bar
  /// and the rail until the floating bar and the top bar (2026-12-08).
  final Color navBar;

  /// Dividers, outlines, progress tracks.
  final Color velvet;

  /// Outlined-button borders, inactive indicators.
  final Color velvetStrong;

  /// Primary text and icons.
  final Color cream;

  /// Long text (synopsis).
  final Color creamSoft;

  /// Captions, metadata, inactive navigation.
  final Color dust;

  /// Decorative only (unwatched episode numerals, disabled).
  final Color dustDim;

  /// Luminous accent for text, icons, active nav, progress, focus rings.
  final Color bulb;

  /// Filled primary CTA buttons and 4K badges.
  final Color bulbFill;

  /// Pressed or hovered primary CTA fill.
  final Color bulbBright;

  /// A primary button held down with the mouse (docs/DESKTOP.md §4).
  final Color bulbDeep;

  /// The floating tab bar's pill behind the current tab: [bulb] at 14 %
  /// over [booth], kept opaque so it costs no blending (DESIGN.md §5).
  final Color bulbGlow;

  /// The pill's 1 dp edge: [bulb] at 30 % over [booth].
  final Color bulbEdge;

  /// The floating tab bar's liquid glass: a darkening of [booth] at 36 %
  /// over the page behind, which shows through blurred and vivid
  /// (DESIGN.md §5).
  final Color glassTint;

  /// The selected tab's capsule on the glass: a frosted white sheen at
  /// 10 %, like Apple's, with no border (the glass draws its rim).
  final Color glassPill;

  /// The floating tab bar's top light: a 1 dp [cream] line at 8 % just
  /// inside the capsule's upper half, as if lit from above (DESIGN.md §5).
  final Color rimLight;

  /// Text and icons on [bulbFill].
  final Color onBulb;

  /// Errors only.
  final Color ember;

  /// Original Marquee palette: deep cocoa & warm bulb gold (default).
  static const marquee = MarqueePalette(
    night: Color(0xFF15100C),
    screen: Color(0xFF000000),
    booth: Color(0xFF221A14),
    boothRaised: Color(0xFF2C221A),
    navBar: Color(0xFF1B1510),
    velvet: Color(0xFF3A2C21),
    velvetStrong: Color(0xFF5A4634),
    cream: Color(0xFFF4EAD7),
    creamSoft: Color(0xFFCDBEA5),
    dust: Color(0xFFB9A88E),
    dustDim: Color(0xFF6E5C47),
    bulb: Color(0xFFF4B740),
    bulbFill: Color(0xFFF4B740),
    bulbBright: Color(0xFFFFD27A),
    bulbDeep: Color(0xFFDCA53A),
    bulbGlow: Color(0xFF3F301A),
    bulbEdge: Color(0xFF614921),
    glassTint: Color(0x5C221A14),
    glassPill: Color(0x1AFFFFFF),
    rimLight: Color(0x14F4EAD7),
    onBulb: Color(0xFF1A1208),
    ember: Color(0xFFE8735A),
  );

  /// Bordeaux Curtain palette: obsidian black, deep Bordeaux wine CTAs,
  /// luminous ruby indicators, warm alabaster ivory text.
  static const bordeaux = MarqueePalette(
    night: Color(0xFF0B0809),
    screen: Color(0xFF000000),
    booth: Color(0xFF181014),
    boothRaised: Color(0xFF24161C),
    navBar: Color(0xFF110C0E),
    velvet: Color(0xFF3D1F2B),
    velvetStrong: Color(0xFF633245),
    cream: Color(0xFFF6ECEE),
    creamSoft: Color(0xFFD4C2C6),
    dust: Color(0xFFB8A2A8),
    dustDim: Color(0xFF6A5058),
    bulb: Color(0xFFEA5A73),
    bulbFill: Color(0xFF9B1B30),
    bulbBright: Color(0xFFB8223B),
    bulbDeep: Color(0xFF7D1526),
    bulbGlow: Color(0xFF351A21),
    bulbEdge: Color(0xFF572631),
    glassTint: Color(0x5C181014),
    glassPill: Color(0x1AFFFFFF),
    rimLight: Color(0x14F6ECEE),
    onBulb: Color(0xFFFFF6F7),
    ember: Color(0xFFF2915E),
  );

  /// Tigris palette: the river at night, deep blue-green surfaces with a
  /// glazed-tile turquoise accent.
  static const tigris = MarqueePalette(
    night: Color(0xFF081214),
    screen: Color(0xFF000000),
    booth: Color(0xFF102024),
    boothRaised: Color(0xFF182D32),
    navBar: Color(0xFF0C191C),
    velvet: Color(0xFF234147),
    velvetStrong: Color(0xFF3B656D),
    cream: Color(0xFFE9F3F0),
    creamSoft: Color(0xFFBFD2CF),
    dust: Color(0xFF9DB6B5),
    dustDim: Color(0xFF4E696C),
    bulb: Color(0xFF45CFC0),
    bulbFill: Color(0xFF45CFC0),
    bulbBright: Color(0xFF7FE8DB),
    bulbDeep: Color(0xFF33AEA1),
    bulbGlow: Color(0xFF17393A),
    bulbEdge: Color(0xFF205553),
    glassTint: Color(0x5C102024),
    glassPill: Color(0x1AFFFFFF),
    rimLight: Color(0x14E9F3F0),
    onBulb: Color(0xFF04211E),
    ember: Color(0xFFF28B6B),
  );

  static MarqueePalette forProfile(AppThemeProfile profile) => switch (profile) {
    AppThemeProfile.marquee => marquee,
    AppThemeProfile.bordeaux => bordeaux,
    AppThemeProfile.tigris => tigris,
  };

  /// The active palette from the enclosing [Theme], falling back to [marquee].
  static MarqueePalette of(BuildContext context) =>
      Theme.of(context).extension<MarqueePalette>() ?? marquee;

  @override
  MarqueePalette copyWith({
    Color? night,
    Color? screen,
    Color? booth,
    Color? boothRaised,
    Color? navBar,
    Color? velvet,
    Color? velvetStrong,
    Color? cream,
    Color? creamSoft,
    Color? dust,
    Color? dustDim,
    Color? bulb,
    Color? bulbFill,
    Color? bulbBright,
    Color? bulbDeep,
    Color? bulbGlow,
    Color? bulbEdge,
    Color? glassTint,
    Color? glassPill,
    Color? rimLight,
    Color? onBulb,
    Color? ember,
  }) => MarqueePalette(
    night: night ?? this.night,
    screen: screen ?? this.screen,
    booth: booth ?? this.booth,
    boothRaised: boothRaised ?? this.boothRaised,
    navBar: navBar ?? this.navBar,
    velvet: velvet ?? this.velvet,
    velvetStrong: velvetStrong ?? this.velvetStrong,
    cream: cream ?? this.cream,
    creamSoft: creamSoft ?? this.creamSoft,
    dust: dust ?? this.dust,
    dustDim: dustDim ?? this.dustDim,
    bulb: bulb ?? this.bulb,
    bulbFill: bulbFill ?? this.bulbFill,
    bulbBright: bulbBright ?? this.bulbBright,
    bulbDeep: bulbDeep ?? this.bulbDeep,
    bulbGlow: bulbGlow ?? this.bulbGlow,
    bulbEdge: bulbEdge ?? this.bulbEdge,
    glassTint: glassTint ?? this.glassTint,
    glassPill: glassPill ?? this.glassPill,
    rimLight: rimLight ?? this.rimLight,
    onBulb: onBulb ?? this.onBulb,
    ember: ember ?? this.ember,
  );

  @override
  MarqueePalette lerp(ThemeExtension<MarqueePalette>? other, double t) {
    if (other is! MarqueePalette) return this;
    return MarqueePalette(
      night: Color.lerp(night, other.night, t)!,
      screen: Color.lerp(screen, other.screen, t)!,
      booth: Color.lerp(booth, other.booth, t)!,
      boothRaised: Color.lerp(boothRaised, other.boothRaised, t)!,
      navBar: Color.lerp(navBar, other.navBar, t)!,
      velvet: Color.lerp(velvet, other.velvet, t)!,
      velvetStrong: Color.lerp(velvetStrong, other.velvetStrong, t)!,
      cream: Color.lerp(cream, other.cream, t)!,
      creamSoft: Color.lerp(creamSoft, other.creamSoft, t)!,
      dust: Color.lerp(dust, other.dust, t)!,
      dustDim: Color.lerp(dustDim, other.dustDim, t)!,
      bulb: Color.lerp(bulb, other.bulb, t)!,
      bulbFill: Color.lerp(bulbFill, other.bulbFill, t)!,
      bulbBright: Color.lerp(bulbBright, other.bulbBright, t)!,
      bulbDeep: Color.lerp(bulbDeep, other.bulbDeep, t)!,
      bulbGlow: Color.lerp(bulbGlow, other.bulbGlow, t)!,
      bulbEdge: Color.lerp(bulbEdge, other.bulbEdge, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassPill: Color.lerp(glassPill, other.glassPill, t)!,
      rimLight: Color.lerp(rimLight, other.rimLight, t)!,
      onBulb: Color.lerp(onBulb, other.onBulb, t)!,
      ember: Color.lerp(ember, other.ember, t)!,
    );
  }
}

/// Shorthand for reading the active [MarqueePalette] inside any widget build.
extension MarqueePaletteContext on BuildContext {
  MarqueePalette get palette => MarqueePalette.of(this);
}

/// Default Marquee palette constants (kept for tests & static references).
/// Widgets should use `context.palette` so theme changes apply live.
abstract final class MarqueeColors {
  static const night = Color(0xFF15100C);
  static const screen = Color(0xFF000000);
  static const booth = Color(0xFF221A14);
  static const boothRaised = Color(0xFF2C221A);
  static const navBar = Color(0xFF1B1510);
  static const velvet = Color(0xFF3A2C21);
  static const velvetStrong = Color(0xFF5A4634);
  static const cream = Color(0xFFF4EAD7);
  static const creamSoft = Color(0xFFCDBEA5);
  static const dust = Color(0xFFB9A88E);
  static const dustDim = Color(0xFF6E5C47);
  static const bulb = Color(0xFFF4B740);
  static const bulbFill = Color(0xFFF4B740);
  static const bulbBright = Color(0xFFFFD27A);
  static const bulbDeep = Color(0xFFDCA53A);
  static const bulbGlow = Color(0xFF3F301A);
  static const bulbEdge = Color(0xFF614921);
  static const glassTint = Color(0x5C221A14);
  static const glassPill = Color(0x1AFFFFFF);
  static const rimLight = Color(0x14F4EAD7);
  static const onBulb = Color(0xFF1A1208);
  static const ember = Color(0xFFE8735A);
}

/// Spacing scale (multiples of 4) and screen gutters (DESIGN.md §3).
abstract final class MarqueeSpace {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 40;

  /// The widest a paragraph gets: about 70 characters of `body` (6.7 dp
  /// each on average in English), the synopsis (docs/DESKTOP.md §5.5).
  static const double measure = 500;

  /// The same 70 characters in `bodyLarge`, the synopsis beside a wide
  /// window's large poster.
  static const double measureLarge = 580;

  /// The widest a list you read gets, at the start edge, on a wide window:
  /// episodes, Downloads, the Activity log (docs/DESKTOP.md §5.5). Poster
  /// rows and grids keep the whole width.
  static const double readingWidth = 900;

  /// The widest a page gets, centred on a wide window (DESIGN.md §3): a
  /// title's large header and its About panel fit it without a gap.
  static const double pageWidth = 1280;

  /// The horizontal padding of a page in a window [width] wide: the
  /// [gutter], or more on a wide window, so the page is at most [pageWidth]
  /// in the middle (DESIGN.md §3). The top bar uses it too, so its contents
  /// line up with the page. Scroll views stay as wide as the window and pad
  /// their content with it; rows scroll past it to the window's edges.
  static double pageGutter(double width) =>
      math.max(gutter(width), (width - pageWidth) / 2);

  /// Horizontal screen padding for a given window width.
  static double gutter(double width) => width >= 1200
      ? 48
      : width >= 600
      ? 32
      : 20;
}

/// Corner radii (DESIGN.md §3).
abstract final class MarqueeRadius {
  static const thumb = Radius.circular(6);
  static const poster = Radius.circular(10);
  static const card = Radius.circular(12);
  static const panel = Radius.circular(16);
}
