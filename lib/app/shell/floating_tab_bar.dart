import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../theme/marquee_colors.dart';
import '../widgets/pressable.dart';
import 'liquid_glass.dart';

/// The phone's tab bar (DESIGN.md §5, decided 2026-12-08): a `booth`
/// capsule floating over the page, 16 dp in from the sides and 12 dp above
/// the bottom edge (and the system's navigation bar), with five icons in
/// equal slots that never move. A `boothRaised` pill sits behind the
/// current tab's `bulb` icon and glides to the next one when the tab
/// changes; the others are `dust`. The names are tooltips (a long press)
/// and what screen readers say.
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
class FloatingTabBar extends StatelessWidget {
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
  final List<({IconData icon, String label})> destinations;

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
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    final still = MediaQuery.disableAnimationsOf(context);
    final palette = context.palette;
    final glass = hasLiquidGlass;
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
          child: Material(
            color: glass ? palette.booth.withAlpha(0) : palette.booth,
            shape: RoundedSuperellipseBorder(
              borderRadius: const BorderRadius.all(Radius.circular(height / 2)),
              // The glass has its own lit edge.
              side: glass ? BorderSide.none : BorderSide(color: palette.velvet),
            ),
            child: SizedBox(
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (glass)
                    Positioned.fill(
                      child: LiquidGlass(
                        tint: palette.booth.withValues(alpha: _glassTint),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _inner),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final slot = box.maxWidth / destinations.length;
                        final pill = slot - gap;
                        return Stack(
                          children: [
                            AnimatedPositionedDirectional(
                              duration: still ? Duration.zero : glide,
                              curve: Curves.easeOutCubic,
                              start: selectedIndex * slot + (slot - pill) / 2,
                              top: (height - pillHeight) / 2,
                              width: pill,
                              height: pillHeight,
                              child: DecoratedBox(
                                key: const ValueKey('tab-pill'),
                                decoration: ShapeDecoration(
                                  color: glass
                                      ? palette.velvetStrong.withValues(
                                          alpha: _glassPill,
                                        )
                                      : palette.boothRaised,
                                  shape: pillShape,
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                for (var i = 0; i < destinations.length; i++)
                                  SizedBox(
                                    width: slot,
                                    height: height,
                                    child: _Tab(
                                      icon: destinations[i].icon,
                                      label: destinations[i].label,
                                      index: i,
                                      count: destinations.length,
                                      selected: i == selectedIndex,
                                      busy: i == busyIndex,
                                      busyLabel: busyLabel,
                                      pillWidth: pill,
                                      still: still,
                                      glass: glass,
                                      onTap: () => onSelected(i),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One tab: its slot is the touch target; its icon fades between `dust`
/// and `bulb` as the pill comes and goes.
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
    required this.glass,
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
  final bool glass;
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
                      : s.hovered || glass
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
