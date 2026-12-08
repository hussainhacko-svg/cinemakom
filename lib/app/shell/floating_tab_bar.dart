import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import '../widgets/pressable.dart';

/// The phone's tab bar (DESIGN.md §5, decided 2026-12-08): a `booth`
/// capsule floating over the page, 16 dp in from the sides and 12 dp above
/// the bottom edge (and the system's navigation bar). The current tab is a
/// `boothRaised` pill with its icon and name in `bulb`; the others are
/// `dust` icons, each with its name as a tooltip and for screen readers.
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

  /// The widest the capsule gets: a phone held sideways keeps it centred
  /// at about its upright size.
  static const maxWidth = 440.0;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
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
            color: MarqueeColors.booth,
            shape: const StadiumBorder(
              side: BorderSide(color: MarqueeColors.velvet),
            ),
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _inner),
                child: LayoutBuilder(
                  builder: (context, box) {
                    // The room the current tab's name has: the bar less the
                    // other tabs and the current pill's icon and padding. A
                    // name wider than this (a big font on a small phone)
                    // shrinks to fit instead of overflowing.
                    final nameRoom = math.max(
                      0.0,
                      box.maxWidth -
                          (destinations.length - 1) * _Tab.width -
                          _Tab.chrome,
                    );
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var i = 0; i < destinations.length; i++)
                          _Tab(
                            icon: destinations[i].icon,
                            label: destinations[i].label,
                            index: i,
                            count: destinations.length,
                            selected: i == selectedIndex,
                            busy: i == busyIndex,
                            busyLabel: busyLabel,
                            nameRoom: nameRoom,
                            onTap: () => onSelected(i),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Space between the capsule's edge and the first and last tab.
  static const _inner = 6.0;
}

/// One tab. Changing tabs takes 250 ms (DESIGN.md §5): the old tab's name
/// folds away as the new one's unfolds, the pill fades across and the
/// icons slide to their new places, all on one curve, so the bar's width
/// stays shared out the whole way. None with `disableAnimations`.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.index,
    required this.count,
    required this.selected,
    required this.busy,
    required this.busyLabel,
    required this.nameRoom,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int index;
  final int count;
  final bool selected;
  final bool busy;
  final String? busyLabel;
  final double nameRoom;
  final VoidCallback onTap;

  /// The pill's height.
  static const height = 48.0;

  /// The width of the other tabs: the least touch target (DESIGN.md §3),
  /// so the current tab's name fits whole on a 360 dp phone ("Downloads"
  /// was shrunk to fit with 48).
  static const width = 44.0;

  /// The current pill around its name: the padding, the icon, the gap,
  /// and the keyboard's focus ring on each side (a 2 dp border, clear until
  /// focused, which Ink pads its child by).
  static const chrome = _ring + _start + _icon + _gap + _end + _ring;

  static const _ring = 2.0;

  static const _start = MarqueeSpace.m;
  static const _end = MarqueeSpace.l;
  static const _icon = 22.0;
  static const _gap = MarqueeSpace.s;

  static const _duration = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final position = MaterialLocalizations.of(context)
        .tabLabel(tabIndex: index + 1, tabCount: count);
    final name = busy && busyLabel != null ? '$label, $busyLabel' : label;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Pressable(
          onTap: onTap,
          label: '$name\n$position',
          borderRadius: pillRadius,
          builder: (context, s) => TweenAnimationBuilder<double>(
            tween: Tween(end: selected ? 1 : 0),
            duration: still ? Duration.zero : _duration,
            curve: Curves.easeOutCubic,
            builder: (context, t, _) {
              final fg = Color.lerp(MarqueeColors.dust, MarqueeColors.bulb, t)!;
              Widget glyph = Icon(icon, size: _icon, color: fg);
              if (busy && !selected) glyph = _withDot(glyph);
              // Ink, not a decorated box: the pill paints on the bar's
              // Material, so a tap's ripple shows over the current tab too.
              return ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: width,
                  minHeight: height,
                  maxHeight: height,
                ),
                child: Ink(
                  decoration: ShapeDecoration(
                    color: MarqueeColors.boothRaised.withValues(alpha: t),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: s.focused
                            ? MarqueeColors.bulb
                            : MarqueeColors.bulb.withAlpha(0),
                        width: _ring,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: _start * t,
                      end: _end * t,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        glyph,
                        if (t > 0) ...[
                          SizedBox(width: _gap * t),
                          _name(text, fg, t),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// The name, [t] of its width, fading in with it.
  Widget _name(MarqueeText text, Color fg, double t) {
    Widget name = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: nameRoom),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: text.label.copyWith(color: fg.withValues(alpha: t)),
        ),
      ),
    );
    if (t < 1) {
      name = ClipRect(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: t,
          child: name,
        ),
      );
    }
    return name;
  }

  Widget _withDot(Widget glyph) => Stack(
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
            color: MarqueeColors.bulb,
            shape: BoxShape.circle,
            border: Border.all(color: MarqueeColors.booth, width: 2),
          ),
        ),
      ),
    ],
  );
}
