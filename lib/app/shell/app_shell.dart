import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/downloads_repository.dart';
import '../l10n/app_localizations.dart';
import '../../features/downloads/download_flow.dart';
import '../../features/search/search_field_requests.dart';
import '../router.dart' show AppRoutes;
import 'desktop_keys.dart';
import 'floating_tab_bar.dart';
import 'nav_layout.dart';
import 'top_bar.dart';

export 'nav_layout.dart';

class _Destination {
  const _Destination(this.icon, this.selectedIcon, this.label);

  final IconData icon;

  /// The filled glyph for the current tab on the floating bar. Search and
  /// Downloads have none in Material's icons, so they keep their own.
  final IconData selectedIcon;
  final String Function(AppLocalizations) label;
}

/// Same order as the router's branches.
final _destinations = [
  _Destination(Icons.home_outlined, Icons.home, (l) => l.navHome),
  _Destination(Icons.search, Icons.search, (l) => l.navSearch),
  _Destination(
    Icons.video_library_outlined,
    Icons.video_library,
    (l) => l.navLibrary,
  ),
  _Destination(Icons.download_outlined, Icons.download, (l) => l.navDownloads),
  _Destination(Icons.settings_outlined, Icons.settings, (l) => l.navSettings),
];

/// The five-tab frame around every main screen. Each tab keeps its own back
/// stack; tapping the active tab again returns it to its first screen.
/// Phones have the floating tab bar at the bottom; desktop windows and
/// tablets the top bar (DESIGN.md §5).
class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    required this.location,
  });

  final StatefulNavigationShell navigationShell;

  /// The current route's path: a new page shows the top bar again.
  final String location;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// The top bar's search field.
  final _searchFocus = FocusNode(debugLabel: 'top bar search');

  StatefulNavigationShell get _shell => widget.navigationShell;

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  void _select(BuildContext context, int index) {
    DesktopKeys.leavePage(context);
    // The bar stays, and so would the focus in its field: another tab
    // isn't searching (and `/` would type itself instead of searching).
    if (index != TopBarTabs.search && _searchFocus.hasFocus) {
      _searchFocus.unfocus();
    }
    if (index == TopBarTabs.downloads) {
      unawaited(ref.read(downloadsRepositoryProvider).reconcile());
    }
    _shell.goBranch(index, initialLocation: index == _shell.currentIndex);
  }

  /// The top bar's field was typed in or clicked ([keepFocus]), or Enter
  /// was pressed in it: Search's first page, where the results are, unless
  /// it's there already.
  void _showResults(bool keepFocus) {
    if (widget.location == AppRoutes.search) return;
    _shell.goBranch(TopBarTabs.search, initialLocation: true);
    if (keepFocus) _focusSearchField();
  }

  /// The page coming in takes the focus as it shows (its route's scope),
  /// so the field asks for it once the page is in.
  void _focusSearchField() {
    _searchFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => DesktopKeys(
    // The router's own Back, as the mouse's back button: a tab's first page
    // goes nowhere instead of quitting.
    onBack: () => GoRouter.of(context).routerDelegate.popRoute(),
    onSearch: () {
      // Search's first page, with the field focused: the top bar's, or
      // the page's own where the bar has none.
      _shell.goBranch(TopBarTabs.search, initialLocation: true);
      if (searchInTopBar(context)) {
        _focusSearchField();
      } else {
        ref.read(searchFieldRequestsProvider).request();
      }
    },
    onTab: (i) => _select(context, i),
    // A context inside the keys, for the bars' taps.
    child: Builder(builder: _frame),
  );

  Widget _frame(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final index = _shell.currentIndex;

    if (navLayoutOf(context) == NavLayout.floating) {
      // A download running or waiting its turn puts a dot on the tab.
      final downloading = ref.watch(downloadingProvider);
      // The page runs on under the floating bar (extendBody): its
      // MediaQuery's bottom padding is the bar's height, and pages leave
      // that much at their end (pageEndSpace).
      return Scaffold(
        extendBody: true,
        body: _shell,
        bottomNavigationBar: FloatingTabBar(
          selectedIndex: index,
          onSelected: (i) => _select(context, i),
          busyIndex: downloading ? TopBarTabs.downloads : null,
          busyLabel: l10n.navDownloading,
          destinations: [
            for (final d in _destinations)
              (
                icon: d.icon,
                selectedIcon: d.selectedIcon,
                label: d.label(l10n),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      body: TopBarFrame(
        // Tab starts at the bar, then the page (docs/DESKTOP.md K4). The
        // page's route is a scope of its own, so Tab finishes the bar
        // before it goes in.
        bar: DesktopKeys.bar(
          child: TopBar(
            selectedIndex: index,
            onSelected: (i) => _select(context, i),
            searchFocus: _searchFocus,
            onSearch: _showResults,
          ),
        ),
        page: DesktopKeys.page(child: _shell),
      ),
    );
  }
}
