import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../../data/repositories/downloads_repository.dart';
import '../brand/cinemakom_mark.dart';
import '../l10n/app_localizations.dart';
import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import '../../features/search/search_field_requests.dart';
import 'desktop_keys.dart';
import 'desktop_rail.dart';

/// Window widths where the navigation changes (DESIGN.md §5).
abstract final class Breakpoints {
  /// From here on, a rail replaces the bottom bar.
  static const rail = 600.0;

  /// From here on, the rail is extended, with the logo and side labels.
  static const extendedRail = 1200.0;
}

enum NavLayout { bar, rail, extendedRail }

NavLayout navLayoutFor(double width) => width >= Breakpoints.extendedRail
    ? NavLayout.extendedRail
    : width >= Breakpoints.rail
    ? NavLayout.rail
    : NavLayout.bar;

class _Destination {
  const _Destination(this.icon, this.label);

  final IconData icon;
  final String Function(AppLocalizations) label;
}

/// Same order as the router's branches.
final _destinations = [
  _Destination(Icons.home_outlined, (l) => l.navHome),
  _Destination(Icons.search, (l) => l.navSearch),
  _Destination(Icons.video_library_outlined, (l) => l.navLibrary),
  _Destination(Icons.download_outlined, (l) => l.navDownloads),
  _Destination(Icons.settings_outlined, (l) => l.navSettings),
];

/// Below this height (dp) the phone and tablet rail leaves out the mark, so
/// all five tabs fit a phone held sideways.
const shortRailHeight = 480.0;

/// The five-tab frame around every main screen. Each tab keeps its own back
/// stack; tapping the active tab again returns it to its first screen.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _downloadsTab = 3;

  void _select(BuildContext context, WidgetRef ref, int index) {
    DesktopKeys.leavePage(context);
    if (index == _downloadsTab) {
      unawaited(ref.read(downloadsRepositoryProvider).reconcile());
    }
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  static const _searchTab = 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DesktopKeys(
    // The router's own Back, as the mouse's back button: a tab's first page
    // goes nowhere instead of quitting.
    onBack: () => GoRouter.of(context).routerDelegate.popRoute(),
    onSearch: () {
      // Search's first page, where the field is.
      navigationShell.goBranch(_searchTab, initialLocation: true);
      ref.read(searchFieldRequestsProvider).request();
    },
    onTab: (i) => _select(context, ref, i),
    // A context inside the keys, for the rail's and the bar's taps.
    child: Builder(builder: (context) => _frame(context, ref)),
  );

  Widget _frame(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final layout = navLayoutFor(MediaQuery.sizeOf(context).width);
    final index = navigationShell.currentIndex;

    if (layout == NavLayout.bar) {
      return Scaffold(
        body: navigationShell,
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: MarqueeColors.boothRaised)),
          ),
          child: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (i) => _select(context, ref, i),
            destinations: [
              for (final d in _destinations)
                NavigationDestination(icon: Icon(d.icon), label: d.label(l10n)),
            ],
          ),
        ),
      );
    }

    final extended = layout == NavLayout.extendedRail;
    // The extended rail sets labels beside the icons, at button size.
    final sideLabel = MarqueeText.of(context).label;
    final leading = Padding(
      padding: const EdgeInsetsDirectional.only(top: 12, bottom: 20),
      child: extended
          ? const CinemakomLogo(markSize: 36)
          : const CinemakomMark(size: 36),
    );
    // A phone held sideways (~360 dp tall) has no room for the mark and all
    // five tabs: Settings fell off the bottom. Short windows drop the mark,
    // and the rail scrolls if a big font still doesn't fit.
    final short = MediaQuery.sizeOf(context).height < shortRailHeight;
    return Scaffold(
      body: Row(
        children: [
          // Tab starts at the rail, then the page (docs/DESKTOP.md K4). The
          // page's route is a scope of its own, so Tab finishes the rail
          // before it goes in.
          DesktopKeys.rail(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                border: BorderDirectional(
                  end: BorderSide(color: MarqueeColors.boothRaised),
                ),
              ),
              child: isDesktop
                  ? DesktopRail(
                      selectedIndex: index,
                      onSelected: (i) => _select(context, ref, i),
                      extended: extended,
                      leading: leading,
                      destinations: [
                        for (final d in _destinations)
                          (icon: d.icon, label: d.label(l10n)),
                      ],
                    )
                  : NavigationRail(
                      selectedIndex: index,
                      onDestinationSelected: (i) => _select(context, ref, i),
                      extended: extended,
                      minExtendedWidth: DesktopRail.extendedWidth,
                      labelType: extended
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      selectedLabelTextStyle: extended
                          ? sideLabel.copyWith(color: MarqueeColors.bulb)
                          : null,
                      unselectedLabelTextStyle: extended
                          ? sideLabel
                                .copyWith(color: MarqueeColors.dust)
                                .withWeight(FontWeight.w500)
                          : null,
                      leading: short ? null : leading,
                      scrollable: true,
                      destinations: [
                        for (final d in _destinations)
                          NavigationRailDestination(
                            icon: Icon(d.icon),
                            label: Text(d.label(l10n)),
                          ),
                      ],
                    ),
            ),
          ),
          Expanded(child: DesktopKeys.page(child: navigationShell)),
        ],
      ),
    );
  }
}
