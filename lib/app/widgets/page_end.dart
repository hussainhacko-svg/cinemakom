import 'package:material_ui/material_ui.dart';

import '../theme/marquee_colors.dart';

/// The space at the end of a scrolling page: [MarqueeSpace.huge], plus
/// what covers the bottom of the screen there (MediaQuery's bottom padding:
/// the phone's floating tab bar, which the page runs on under, and the
/// system's navigation bar). The page's last item scrolls clear of both.
double pageEndSpace(BuildContext context) =>
    MarqueeSpace.huge + MediaQuery.paddingOf(context).bottom;

/// [pageEndSpace] as the last sliver of a page.
class SliverPageEnd extends StatelessWidget {
  const SliverPageEnd({super.key});

  @override
  Widget build(BuildContext context) =>
      SliverToBoxAdapter(child: SizedBox(height: pageEndSpace(context)));
}

/// Keeps [child] out of what covers the bottom of the screen (the phone's
/// floating tab bar, the system's navigation bar): for a page's message,
/// loader or error that is centred in the page, so it sits in the middle of
/// what the user can see.
class AboveBottomBar extends StatelessWidget {
  const AboveBottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    child: child,
  );
}
