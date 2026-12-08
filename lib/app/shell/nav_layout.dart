import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';

/// Window widths where the layout changes (DESIGN.md §5).
abstract final class Breakpoints {
  /// From here on, the top bar replaces the phone's floating tab bar, and
  /// pickers and menus open as panels instead of sheets.
  static const wide = 600.0;
}

/// The navigation around the five tabs (DESIGN.md §5, decided 2026-12-08).
enum NavLayout {
  /// The phone's floating tab bar at the bottom.
  floating,

  /// The top bar: desktop windows and tablets.
  top,
}

NavLayout navLayoutFor(double width) =>
    width >= Breakpoints.wide ? NavLayout.top : NavLayout.floating;

/// The navigation for this screen: [navLayoutFor] its width, except that a
/// phone keeps its tab bar when held sideways (owner's decision 2026-12-08,
/// DESIGN.md §5). A phone is an Android screen under 600 dp on its short
/// side; tablets are wider.
NavLayout navLayoutOf(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (isMobile && size.shortestSide < Breakpoints.wide) {
    return NavLayout.floating;
  }
  return navLayoutFor(size.width);
}
