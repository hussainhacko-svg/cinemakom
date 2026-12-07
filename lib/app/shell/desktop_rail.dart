import 'package:material_ui/material_ui.dart';

import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import '../widgets/pressable.dart';

/// The navigation rail on Linux and Windows (docs/DESKTOP.md §8.1).
///
/// Material's `NavigationRail` can't show the click cursor or draw our
/// hover (its ink well takes no cursor), so desktop draws its own rail at
/// Material's sizes: a 56 × 32 pill per tab, labels under the icons, or
/// beside them in the [extended] rail (232 dp). Tablets keep Material's.
class DesktopRail extends StatelessWidget {
  const DesktopRail({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.extended,
    required this.leading,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool extended;
  final Widget leading;
  final List<({IconData icon, String label})> destinations;

  static const extendedWidth = 232.0;
  static const _compactMinWidth = 80.0;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (var i = 0; i < destinations.length; i++)
        _RailItem(
          icon: destinations[i].icon,
          label: destinations[i].label,
          index: i,
          count: destinations.length,
          selected: i == selectedIndex,
          extended: extended,
          onTap: () => onSelected(i),
        ),
    ];
    return Material(
      color: context.palette.navBar,
      child: SizedBox(
        height: double.infinity,
        child: IntrinsicWidth(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: extended ? extendedWidth : _compactMinWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: MarqueeSpace.s),
                Center(child: leading),
                const SizedBox(height: MarqueeSpace.s),
                ...items,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.index,
    required this.count,
    required this.selected,
    required this.extended,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int index;
  final int count;
  final bool selected;
  final bool extended;
  final VoidCallback onTap;

  static const _pill = Size(56, 32);

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final tab = MaterialLocalizations.of(context)
        .tabLabel(tabIndex: index + 1, tabCount: count);
    final duration = stateDuration(context);
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        label: '$label\n$tab',
        builder: (context, s) {
          // docs/DESKTOP.md §4: hover lights an unselected tab cream on a
          // booth pill; the selected tab stays bulb on boothRaised.
          final active = s.hovered || s.pressed;
          final fg = selected
              ? context.palette.bulb
              : active
              ? context.palette.cream
              : context.palette.dust;
          final pill = selected
              ? (s.pressed ? context.palette.velvet : context.palette.boothRaised)
              : s.pressed
              ? context.palette.boothRaised
              : s.hovered
              ? context.palette.booth
              : context.palette.booth.withAlpha(0);
          final indicator = AnimatedContainer(
            duration: duration,
            curve: Curves.easeOut,
            width: _pill.width,
            height: _pill.height,
            decoration: ShapeDecoration(
              color: pill,
              shape: const StadiumBorder(),
            ),
            foregroundDecoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(
                  color: s.focused
                      ? context.palette.bulb
                      : context.palette.bulb.withAlpha(0),
                  width: 2,
                ),
              ),
            ),
            child: Icon(icon, size: 22, color: fg),
          );
          final style = extended
              ? (selected
                    ? text.label.copyWith(color: fg)
                    : text.label
                          .copyWith(color: fg)
                          .withWeight(FontWeight.w500))
              : (selected
                    ? text.navLabel
                          .copyWith(color: fg)
                          .withWeight(FontWeight.w600)
                    : text.navLabel.copyWith(color: fg));
          final labelText = AnimatedDefaultTextStyle(
            duration: duration,
            curve: Curves.easeOut,
            style: style,
            child: Text(label, maxLines: 1, softWrap: false),
          );
          if (extended) {
            return SizedBox(
              height: 44,
              child: Row(
                children: [
                  const SizedBox(width: MarqueeSpace.m),
                  indicator,
                  const SizedBox(width: MarqueeSpace.m),
                  labelText,
                  const SizedBox(width: MarqueeSpace.xxl),
                ],
              ),
            );
          }
          return Padding(
            padding: const EdgeInsetsDirectional.only(
              start: MarqueeSpace.s,
              end: MarqueeSpace.s,
              bottom: MarqueeSpace.m,
            ),
            child: Column(
              children: [
                indicator,
                const SizedBox(height: MarqueeSpace.xs),
                labelText,
              ],
            ),
          );
        },
      ),
    );
  }
}
