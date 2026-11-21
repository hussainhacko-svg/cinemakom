import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import 'marquee_colors.dart';
import 'marquee_text.dart';

/// Picks a value by the button's state: disabled, then pressed, hovered,
/// and [normal] (docs/DESKTOP.md §4).
WidgetStateProperty<T> _byState<T>({
  required T normal,
  T? hovered,
  T? pressed,
  T? disabled,
}) => WidgetStateProperty.resolveWith((states) {
  if (states.contains(WidgetState.disabled)) return disabled ?? normal;
  if (states.contains(WidgetState.pressed)) return pressed ?? hovered ?? normal;
  if (states.contains(WidgetState.hovered)) return hovered ?? normal;
  return normal;
});

/// A 2 px ring outside the button's shape while the keyboard focuses it,
/// else [normal] (docs/DESKTOP.md §4).
WidgetStateProperty<BorderSide?> _sideByState({
  required Color ring,
  BorderSide? normal,
  BorderSide? hovered,
}) => WidgetStateProperty.resolveWith((states) {
  if (states.contains(WidgetState.focused) &&
      !states.contains(WidgetState.disabled)) {
    return BorderSide(
      color: ring,
      width: 2,
      strokeAlign: BorderSide.strokeAlignOutside,
    );
  }
  if (states.contains(WidgetState.hovered)) return hovered ?? normal;
  return normal;
});

extension on ButtonStyle {
  /// This style with [top]'s non-null fields over it.
  ButtonStyle under(ButtonStyle? top) => top?.merge(this) ?? this;
}

const _noOverlay = WidgetStatePropertyAll<Color?>(Colors.transparent);
const _stateAnimation = Duration(milliseconds: 150);

/// The looks of DESIGN.md §5 for a button whose own style sets its colours
/// (the player's controls, over the video): [hovered] and [pressed] fills
/// over [normal], [hoveredSide] while hovered, a 2 px [ring] outside it for
/// the keyboard, the hand and no overlay. Elsewhere than desktop, [style]
/// as it is.
ButtonStyle withMarqueeStates(
  ButtonStyle style, {
  Color? normal,
  required Color hovered,
  required Color pressed,
  BorderSide? side,
  BorderSide? hoveredSide,
  Color ring = MarqueeColors.bulb,
  bool? desktop,
}) {
  if (!(desktop ?? isDesktop)) return style;
  return ButtonStyle(
    backgroundColor: _byState<Color?>(
      normal: normal ?? Colors.transparent,
      hovered: hovered,
      pressed: pressed,
    ),
    side: _sideByState(ring: ring, normal: side, hovered: hoveredSide),
    overlayColor: _noOverlay,
    mouseCursor: WidgetStateMouseCursor.clickable,
    animationDuration: _stateAnimation,
  ).merge(style);
}

/// The style of an icon button with an optional [fill] and [border] (the
/// hero's Favorite is `booth` with a `velvet` border). On desktop it adds
/// the hover, press and focus looks from docs/DESKTOP.md §4; elsewhere it
/// is the plain [fill] and [border].
ButtonStyle marqueeIconButtonStyle({
  Color? fill,
  Color? border,
  Size? fixedSize,
  MarqueePalette palette = MarqueePalette.marquee,
  bool? desktop,
}) {
  final side = border == null ? null : BorderSide(color: border);
  final base = IconButton.styleFrom(
    foregroundColor: palette.cream,
    backgroundColor: fill,
    side: side,
    minimumSize: const Size(44, 44),
    fixedSize: fixedSize,
    iconSize: 18,
  );
  if (!(desktop ?? isDesktop)) return base;
  return base.copyWith(
    backgroundColor: _byState<Color?>(
      normal: fill ?? Colors.transparent,
      hovered: palette.boothRaised,
      pressed: palette.velvet,
    ),
    side: _sideByState(ring: palette.bulb, normal: side),
    overlayColor: _noOverlay,
    mouseCursor: WidgetStateMouseCursor.clickable,
    animationDuration: _stateAnimation,
  );
}

/// Builds Cinemakom's dark theme for [palette] (default: [MarqueePalette.marquee]).
/// [arabic] only changes letter-spacing (see [MarqueeText]); colours and shapes
/// are identical in both languages. [text] swaps in another size table of the
/// same type scale (the TV's, docs/TV.md §6.2); it must match [arabic].
///
/// [desktop] (default: [isDesktop]) adds the mouse looks: hover and press
/// colours, the click cursor and no ripple (docs/DESKTOP.md §4). Phones and
/// the TV keep Material's ripple and focus overlay.
ThemeData buildMarqueeTheme({
  required bool arabic,
  MarqueePalette palette = MarqueePalette.marquee,
  MarqueeText? text,
  bool? desktop,
}) {
  text ??= MarqueeText(arabic: arabic, palette: palette);
  final mouse = desktop ?? isDesktop;
  final c = palette.night;

  WidgetStateProperty<T> selected<T>(T on, T off) =>
      WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? on : off,
      );

  final scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: palette.bulbFill,
    onPrimary: palette.onBulb,
    primaryContainer: palette.boothRaised,
    onPrimaryContainer: palette.cream,
    secondary: palette.creamSoft,
    onSecondary: c,
    tertiary: palette.bulbBright,
    onTertiary: palette.onBulb,
    error: palette.ember,
    onError: c,
    surface: c,
    onSurface: palette.cream,
    onSurfaceVariant: palette.dust,
    surfaceContainerLowest: c,
    surfaceContainerLow: palette.navBar,
    surfaceContainer: palette.booth,
    surfaceContainerHigh: palette.boothRaised,
    surfaceContainerHighest: palette.velvet,
    outline: palette.velvetStrong,
    outlineVariant: palette.velvet,
    inverseSurface: palette.cream,
    onInverseSurface: c,
    inversePrimary: palette.onBulb,
    shadow: Colors.transparent,
    scrim: const Color(0xCC000000),
    surfaceTint: Colors.transparent,
  );

  const pill = StadiumBorder();
  const panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(MarqueeRadius.panel),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [palette],
    scaffoldBackgroundColor: c,
    canvasColor: c,
    textTheme: text.textTheme,
    // Cheaper than the default sparkle effect. Desktop has no ripple at all
    // (docs/DESKTOP.md rule 3).
    splashFactory: mouse ? NoSplash.splashFactory : InkRipple.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: c,
      foregroundColor: palette.cream,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: text.sectionTitle,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.navBar,
      height: 72,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      // The active tab sits on a boothRaised pill (DESIGN.md §5).
      indicatorColor: palette.boothRaised,
      indicatorShape: pill,
      iconTheme: selected(
        IconThemeData(color: palette.bulb, size: 22),
        IconThemeData(color: palette.dust, size: 22),
      ),
      labelTextStyle: selected(
        text.navLabel
            .copyWith(color: palette.bulb)
            .withWeight(FontWeight.w600),
        text.navLabel.copyWith(color: palette.dust),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: palette.navBar,
      elevation: 0,
      indicatorColor: palette.boothRaised,
      indicatorShape: pill,
      useIndicator: true,
      selectedIconTheme: IconThemeData(color: palette.bulb, size: 22),
      unselectedIconTheme: IconThemeData(color: palette.dust, size: 22),
      selectedLabelTextStyle: text.navLabel
          .copyWith(color: palette.bulb)
          .withWeight(FontWeight.w600),
      unselectedLabelTextStyle: text.navLabel.copyWith(color: palette.dust),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            backgroundColor: palette.bulbFill,
            foregroundColor: palette.onBulb,
            disabledBackgroundColor: palette.velvet,
            disabledForegroundColor: palette.dustDim,
            minimumSize: const Size(64, 48),
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
            shape: pill,
            textStyle: text.label,
          ).under(
            mouse
                ? ButtonStyle(
                    backgroundColor: _byState<Color?>(
                      normal: palette.bulbFill,
                      hovered: palette.bulbBright,
                      pressed: palette.bulbDeep,
                      disabled: palette.velvet,
                    ),
                    side: _sideByState(ring: palette.cream),
                    overlayColor: _noOverlay,
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    animationDuration: _stateAnimation,
                  )
                : null,
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            foregroundColor: palette.cream,
            side: BorderSide(color: palette.velvetStrong),
            minimumSize: const Size(64, 44),
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            shape: pill,
            textStyle: text.label.withWeight(FontWeight.w500),
          ).under(
            mouse
                ? ButtonStyle(
                    backgroundColor: _byState<Color?>(
                      normal: Colors.transparent,
                      hovered: palette.booth,
                      pressed: palette.boothRaised,
                    ),
                    side: _sideByState(
                      ring: palette.bulb,
                      normal: BorderSide(color: palette.velvetStrong),
                      hovered: BorderSide(color: palette.cream),
                    ),
                    overlayColor: _noOverlay,
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    animationDuration: _stateAnimation,
                  )
                : null,
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style:
          TextButton.styleFrom(
            foregroundColor: palette.bulb,
            minimumSize: const Size(44, 44),
            textStyle: text.label.withWeight(FontWeight.w500),
          ).under(
            mouse
                ? ButtonStyle(
                    foregroundColor: _byState<Color?>(
                      normal: palette.bulb,
                      hovered: palette.bulbBright,
                      pressed: palette.bulb,
                      disabled: palette.dustDim,
                    ),
                    textStyle: WidgetStateProperty.resolveWith((states) {
                      final style = text!.label.withWeight(FontWeight.w500);
                      return states.contains(WidgetState.hovered) &&
                              !states.contains(WidgetState.pressed)
                          ? style.copyWith(decoration: TextDecoration.underline)
                          : style;
                    }),
                    side: _sideByState(ring: palette.bulb),
                    overlayColor: _noOverlay,
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    animationDuration: _stateAnimation,
                  )
                : null,
          ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: marqueeIconButtonStyle(palette: palette, desktop: mouse),
    ),
    listTileTheme: ListTileThemeData(
      mouseCursor: mouse ? WidgetStateMouseCursor.clickable : null,
    ),
    iconTheme: IconThemeData(color: palette.cream, size: 22),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.bulb,
      linearTrackColor: palette.velvet,
      linearMinHeight: 3,
    ),
    dividerTheme: DividerThemeData(
      color: palette.velvet,
      thickness: 1,
      space: 1,
    ),
    cardTheme: CardThemeData(
      color: palette.booth,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(MarqueeRadius.card),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.booth,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: MarqueeRadius.panel),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.booth,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: panelShape,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.boothRaised,
      contentTextStyle: text.body.copyWith(color: palette.cream),
      actionTextColor: palette.bulb,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(MarqueeRadius.card),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.booth,
      selectedColor: palette.bulbFill,
      side: BorderSide(color: palette.velvet),
      labelStyle: text.label.withWeight(FontWeight.w500),
      secondaryLabelStyle: text.label.copyWith(color: palette.onBulb),
      shape: pill,
      showCheckmark: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.booth,
      hintStyle: text.body.copyWith(color: palette.dust),
      contentPadding: const EdgeInsetsDirectional.symmetric(
        horizontal: 18,
        vertical: 12,
      ),
      border: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        borderSide: BorderSide(color: palette.velvet),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        borderSide: BorderSide(color: palette.velvet),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        borderSide: BorderSide(color: palette.bulb, width: 1.5),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.bulb,
      selectionColor: palette.bulb.withValues(alpha: 0.35),
      selectionHandleColor: palette.bulb,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(palette.velvetStrong),
      radius: const Radius.circular(4),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.boothRaised,
        borderRadius: const BorderRadius.all(MarqueeRadius.thumb),
      ),
      textStyle: text.caption.copyWith(color: palette.cream),
    ),
    focusColor: palette.bulb.withValues(alpha: 0.2),
    // Each clickable thing draws its own hover (Pressable, the button
    // themes), not Material's flat cream wash (docs/DESKTOP.md §5.2).
    hoverColor: mouse
        ? Colors.transparent
        : palette.cream.withValues(alpha: 0.08),
    highlightColor: Colors.transparent,
  );
}
