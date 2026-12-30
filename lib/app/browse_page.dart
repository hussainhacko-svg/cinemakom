import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// A page of the phone and desktop router (the TV has its own). The same as
/// go_router's own [MaterialPage], but Android's back swipe closes it only
/// while it's the page on screen.
///
/// The swipe (predictive back) isn't an ordinary Back, which go_router gives
/// to the right navigator: Flutter asks every page whether it goes away, and
/// a page says yes when it's on top of its own navigator. A page in a tab is,
/// also with the poster, a dialog or the player over the tabs, or in a tab
/// that isn't showing. So a swipe closed the title under the open poster, and
/// the title along with the player. When no page says yes, the swipe becomes
/// an ordinary Back.
class BrowsePage extends MaterialPage<void> {
  BrowsePage({required GoRouterState state, required super.child})
    : super(
        key: state.pageKey,
        name: state.name ?? state.path,
        arguments: <String, String>{
          ...state.pathParameters,
          ...state.uri.queryParameters,
        },
        restorationId: state.pageKey.value,
      );

  @override
  Route<void> createRoute(BuildContext context) => _BrowseRoute(page: this);
}

class _BrowseRoute extends PageRoute<void>
    with MaterialRouteTransitionMixin<void> {
  _BrowseRoute({required BrowsePage page}) : super(settings: page);

  BrowsePage get _page => settings as BrowsePage;

  @override
  Widget buildContent(BuildContext context) => _page.child;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get popGestureEnabled => super.popGestureEnabled && _onScreen;

  /// Nothing covers the navigators this page is in, and its tab is the one
  /// showing (the others' tickers are off).
  bool get _onScreen {
    var navigator = this.navigator;
    while (navigator != null) {
      final context = navigator.context;
      if (!TickerMode.getValuesNotifier(context).value.enabled) return false;
      final around = ModalRoute.of(context);
      if (around == null) return true;
      if (!around.isCurrent) return false;
      navigator = around.navigator;
    }
    return false;
  }
}
