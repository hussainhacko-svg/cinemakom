import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../theme/marquee_colors.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/pressable.dart';
import 'liquid_glass.dart' as ios_glass;

/// The phone's tab bar (DESIGN.md §5, decided 2026-12-08): a `booth`
/// capsule floating over the page, 16 dp in from the sides and 12 dp above
/// the bottom edge (and the system's navigation bar), with five icons in
/// equal slots that never move. A `bulbGlow` pill with a `bulbEdge` rim
/// sits behind the current tab's filled `bulb` icon and glides to the
/// next one when the tab changes; the others are outlined and `dust`.
/// The capsule has a `velvetStrong` outline and a faint `rimLight` line
/// inside its upper half, as if lit from above (owner, 2026-12-10: the
/// bar felt flat). On a phone that can run it the capsule is liquid glass
/// ([LiquidGlass], [liquidGlassProvider]), with a see-through `glassPill`.
/// The names are tooltips (a long press) and what screen readers say.
///
/// No ripple: the gliding pill is the tap's answer. (The first version
/// grew the current tab to show its name; a tap's ripple was sized to the
/// small tab it started on, and the growing names made every icon move.)
///
/// On iPhones with iOS 26 or later the capsule is the system's Liquid Glass
/// instead (owner, 2026-12-09): the page shows through it, the pill lets
/// some of it through, and the idle icons are `cream` to stay readable
/// over any poster.
///
/// It's the Scaffold's `bottomNavigationBar` with `extendBody`, so the page
/// scrolls on under it and around it; pages leave [height] plus the system
/// inset at their end (`pageEndSpace`) so their last item scrolls clear.
class FloatingTabBar extends ConsumerWidget {
  const FloatingTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
    this.busyIndex,
    this.busyLabel,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<({IconData icon, IconData selectedIcon, String label})>
  destinations;

  /// The tab that shows a `bulb` dot while it isn't current (Downloads,
  /// while a download runs), and what screen readers add to its name.
  final int? busyIndex;
  final String? busyLabel;

  /// The capsule's height.
  static const height = 64.0;

  /// Space between the capsule and the screen's sides.
  static const sideMargin = MarqueeSpace.l;

  /// Space between the capsule and the bottom edge (above the system's
  /// navigation bar).
  static const bottomMargin = MarqueeSpace.m;

  /// The pill behind the current icon: 48 tall and [gap] in from every
  /// side of the capsule (top, bottom, and the ends at the first and last
  /// tab), so its rounding is concentric with the capsule's (radius 24 in
  /// 32). Its slot less two half-gaps wide.
  static const pillHeight = 48.0;

  /// The pill's shape. The capsule and the pill have continuous corners
  /// (a rounded superellipse, as Apple draws them): the curve eases out of
  /// the straight edge instead of a circle's sudden bend (owner,
  /// 2026-12-08; the bar only for now).
  static const pillShape = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(pillHeight / 2)),
  );

  /// The space between the pill and the capsule, on every side.
  static const gap = (height - pillHeight) / 2;

  /// How long the pill takes to glide to the next tab (DESIGN.md §3: a
  /// page change), none with `disableAnimations`.
  static const glide = Duration(milliseconds: 250);

  /// Space between the capsule's edge and the first and last slot: half
  /// the gap, the slot gives the other half.
  static const _inner = gap / 2;

  /// How much of `booth` tints the glass, and of `velvetStrong` makes
  /// the pill on it: it shows on a dark page, and the `bulb` icon still
  /// reads over a white poster.
  static const _glassTint = 0.6;
  static const _glassPill = 0.7;

  /// The widest the capsule gets: a phone held sideways keeps it centred
  /// at about its upright size.
  static const maxWidth = 440.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nativeGlass = hasLiquidGlass;
    final shaderGlass =
        !nativeGlass && ref.watch(liquidGlassProvider.select((m) => m.shown));
    final onGlass = nativeGlass || shaderGlass;
    final inset = MediaQuery.paddingOf(context).bottom;
    final still = MediaQuery.disableAnimationsOf(context);
    final palette = context.palette;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        sideMargin,
        0,
        sideMargin,
        bottomMargin + inset,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final slot = (width - 2 * _inner) / destinations.length;
              final pill = slot - gap;
              final rtl = Directionality.of(context) == TextDirection.rtl;
              final tabs = Padding(
                padding: const EdgeInsets.symmetric(horizontal: _inner),
                child: Row(
                  children: [
                    for (var i = 0; i < destinations.length; i++)
                      SizedBox(
                        width: slot,
                        height: height,
                        child: _Tab(
                          icon: i == selectedIndex
                              ? destinations[i].selectedIcon
                              : destinations[i].icon,
                          label: destinations[i].label,
                          index: i,
                          count: destinations.length,
                          selected: i == selectedIndex,
                          busy: i == busyIndex,
                          busyLabel: busyLabel,
                          pillWidth: pill,
                          still: still,
                          onGlass: onGlass,
                          onTap: () => onSelected(i),
                        ),
                      ),
                  ],
                ),
              );
              // The pill glides between slots, and the glass's lens with
              // it: both from this one animation.
              return TweenAnimationBuilder<double>(
                tween: Tween(end: selectedIndex.toDouble()),
                duration: still ? Duration.zero : glide,
                curve: Curves.easeOutCubic,
                child: tabs,
                builder: (context, at, tabs) {
                  final start = _inner + at * slot + (slot - pill) / 2;
                  final pillRect = Rect.fromLTWH(
                    rtl ? width - start - pill : start,
                    (height - pillHeight) / 2,
                    pill,
                    pillHeight,
                  );
                  final capsule = Material(
                    type: shaderGlass
                        ? MaterialType.transparency
                        : MaterialType.canvas,
                    color: nativeGlass
                        ? palette.booth.withAlpha(0)
                        : shaderGlass
                        ? null
                        : palette.booth,
                    // On glass the edge is the glass's own, lit by the
                    // system (iOS) or the shader (Android).
                    shape: RoundedSuperellipseBorder(
                      borderRadius: const BorderRadius.all(
                        Radius.circular(height / 2),
                      ),
                      side: onGlass
                          ? BorderSide.none
                          : BorderSide(color: palette.velvetStrong),
                    ),
                    child: CustomPaint(
                      key: const ValueKey('tab-top-light'),
                      foregroundPainter: onGlass
                          ? null
                          : _TopLight(color: palette.rimLight),
                      child: SizedBox(
                        height: height,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            if (nativeGlass)
                              Positioned.fill(
                                child: ios_glass.LiquidGlass(
                                  tint: palette.booth.withValues(
                                    alpha: _glassTint,
                                  ),
                                ),
                              ),
                            Positioned.fromRect(
                              rect: pillRect,
                              child: DecoratedBox(
                                key: const ValueKey('tab-pill'),
                                decoration: ShapeDecoration(
                                  color: nativeGlass
                                      ? palette.velvetStrong.withValues(
                                          alpha: _glassPill,
                                        )
                                      : shaderGlass
                                      ? palette.glassPill
                                      : palette.bulbGlow,
                                  shape: pillShape.copyWith(
                                    side: onGlass
                                        ? BorderSide.none
                                        : BorderSide(color: palette.bulbEdge),
                                  ),
                                ),
                              ),
                            ),
                            tabs!,
                          ],
                        ),
                      ),
                    ),
                  );
                  if (!shaderGlass) return capsule;
                  return LiquidGlass(
                    radius: height / 2,
                    lens: pillRect,
                    lensRadius: pillHeight / 2,
                    tint: palette.glassTint,
                    child: capsule,
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One tab: its slot is the touch target; its icon fades between `dust`
/// and `bulb` as the pill comes and goes, and is filled while current.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.index,
    required this.count,
    required this.selected,
    required this.busy,
    required this.busyLabel,
    required this.pillWidth,
    required this.still,
    required this.onGlass,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int index;
  final int count;
  final bool selected;
  final bool busy;
  final String? busyLabel;
  final double pillWidth;
  final bool still;

  /// On liquid glass the others are `cream`, like Apple's: `dust` faded
  /// over bright posters seen through it.
  final bool onGlass;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final position = MaterialLocalizations.of(context)
        .tabLabel(tabIndex: index + 1, tabCount: count);
    final name = busy && busyLabel != null ? '$label, $busyLabel' : label;
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Pressable(
          onTap: onTap,
          label: '$name\n$position',
          borderRadius: pillRadius,
          ripple: false,
          builder: (context, s) => Center(
            // The keyboard's ring, where the pill is or would be.
            child: Container(
              width: pillWidth,
              height: FloatingTabBar.pillHeight,
              foregroundDecoration: ShapeDecoration(
                shape: FloatingTabBar.pillShape.copyWith(
                  side: BorderSide(
                    color: s.focused
                        ? context.palette.bulb
                        : context.palette.bulb.withAlpha(0),
                    width: 2,
                  ),
                ),
              ),
              alignment: Alignment.center,
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(
                  end: selected
                      ? context.palette.bulb
                      : s.hovered || onGlass
                      ? context.palette.cream
                      : context.palette.dust,
                ),
                duration: still ? Duration.zero : FloatingTabBar.glide,
                curve: Curves.easeOutCubic,
                builder: (context, color, _) {
                  final glyph = Icon(icon, size: 22, color: color);
                  return busy && !selected ? _withDot(context, glyph) : glyph;
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _withDot(BuildContext context, Widget glyph) => Stack(
    clipBehavior: Clip.none,
    children: [
      glyph,
      PositionedDirectional(
        top: -2,
        end: -3,
        child: Container(
          key: const ValueKey('tab-busy-dot'),
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: context.palette.bulb,
            shape: BoxShape.circle,
            border: Border.all(color: context.palette.booth, width: 2),
          ),
        ),
      ),
    ],
  );
}

/// The capsule's top light (DESIGN.md §5): a 1 dp `rimLight` line just
/// inside the outline, along the upper half only, as if lit from above.
/// A stroke, not a gradient or a shadow: no layer, no blur.
class _TopLight extends CustomPainter {
  const _TopLight({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // The outline is the capsule's outer 1 dp; the light runs on the next.
    const inset = 1.5;
    final rect = (Offset.zero & size).deflate(inset);
    final path = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.all(Radius.circular(rect.height / 2)),
    ).getOuterPath(rect);
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, size.width, size.height / 2))
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = color,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_TopLight oldDelegate) => oldDelegate.color != color;
}
