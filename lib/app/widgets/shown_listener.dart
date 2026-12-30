import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Tells a page when it's covered (another tab, a page over it) or on screen
/// again, without rebuilding it: `TickerMode.valuesOf` in a page makes the
/// whole page depend on it, and Home was rebuilt in the first frame of every
/// title opened over it (docs/OPTIMIZATION.md §2.1).
mixin ShownListener<T extends StatefulWidget> on State<T> {
  ValueListenable<TickerModeData>? _mode;

  /// On screen: its tab is the one showing and no page covers it.
  bool get shown => _mode?.value.enabled ?? true;

  /// [shown] changed. Called while the tree above builds: `setState` is fine
  /// here, for what really has to change.
  void shownChanged();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void activate() {
    super.activate();
    _listen();
  }

  @override
  void dispose() {
    _mode?.removeListener(shownChanged);
    super.dispose();
  }

  void _listen() {
    final mode = TickerMode.getValuesNotifier(context);
    if (mode == _mode) return;
    _mode?.removeListener(shownChanged);
    _mode = mode..addListener(shownChanged);
  }
}
