import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../layout_key.dart';
import '../widgets/error_view.dart';

/// Esc, Alt+← (Linux/Windows) and ⌘← / ⌘[ (macOS): back, as the back pill
/// and the mouse's back button.
class GoBackIntent extends Intent {
  const GoBackIntent({this.escape = false});

  /// Esc leaves a text field first.
  final bool escape;
}

/// Ctrl+F / ⌘F and `/`: the Search tab, with its field focused.
class OpenSearchIntent extends Intent {
  const OpenSearchIntent({this.slash = false});

  /// `/` types itself in a text field instead.
  final bool slash;
}

/// Tab when nothing in particular has the focus (at the start, after a
/// tab switch or leaving a text field): the bar's first tab. Also round
/// the bar when the page has nothing to stop on (an empty Downloads),
/// instead of stopping on the page itself, where nothing shows.
class _TabIntent extends Intent {
  const _TabIntent({required this.forward});

  final bool forward;
}

/// Ctrl+1–5 (Linux/Windows), ⌘1–5 and ⌘, (macOS): a tab, as tapping it.
class OpenTabIntent extends Intent {
  const OpenTabIntent(this.index);

  final int index;
}

/// The standard desktop keys around the five tabs (docs/DESKTOP.md §5.4,
/// decision 5), on Linux, Windows and macOS. They work wherever the focus is
/// in the tabs. Dialogs, menus and the player sit above the tabs, so their
/// own keys (Esc closes a dialog, the player's keys) come first and these
/// never reach them.
///
/// It also keeps the focus ring for the keyboard (rule 5): a key press
/// shows it, a click hides it. Flutter's own choice counts a mouse as a
/// keyboard, so a ring Tab left on a poster stayed lit while the mouse
/// clicked elsewhere.
class DesktopKeys extends StatefulWidget {
  const DesktopKeys({
    super.key,
    required this.onBack,
    required this.onSearch,
    required this.onTab,
    required this.child,
  });

  final VoidCallback onBack;
  final VoidCallback onSearch;
  final ValueChanged<int> onTab;
  final Widget child;

  static Map<ShortcutActivator, Intent> get shortcuts =>
      isMacOs ? _macShortcuts : _shortcuts;

  static const _commonShortcuts = <ShortcutActivator, Intent>{
    CharacterActivator('/'): OpenSearchIntent(slash: true),
    SingleActivator(LogicalKeyboardKey.escape): GoBackIntent(escape: true),
    SingleActivator(LogicalKeyboardKey.tab): _TabIntent(forward: true),
    SingleActivator(LogicalKeyboardKey.tab, shift: true): _TabIntent(
      forward: false,
    ),
    SingleActivator(LogicalKeyboardKey.f5): RetryIntent(),
  };

  static const _shortcuts = <ShortcutActivator, Intent>{
    ..._commonShortcuts,
    LayoutKey(LogicalKeyboardKey.keyF, PhysicalKeyboardKey.keyF, control: true):
        OpenSearchIntent(),
    LayoutKey(
      LogicalKeyboardKey.digit1,
      PhysicalKeyboardKey.digit1,
      control: true,
    ): OpenTabIntent(
      0,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit2,
      PhysicalKeyboardKey.digit2,
      control: true,
    ): OpenTabIntent(
      1,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit3,
      PhysicalKeyboardKey.digit3,
      control: true,
    ): OpenTabIntent(
      2,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit4,
      PhysicalKeyboardKey.digit4,
      control: true,
    ): OpenTabIntent(
      3,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit5,
      PhysicalKeyboardKey.digit5,
      control: true,
    ): OpenTabIntent(
      4,
    ),
    // Back in both directions: browsers keep Alt+← in Arabic too.
    SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): GoBackIntent(),
    LayoutKey(LogicalKeyboardKey.keyR, PhysicalKeyboardKey.keyR, control: true):
        _TypingRetryIntent(),
  };

  static const _macShortcuts = <ShortcutActivator, Intent>{
    ..._commonShortcuts,
    LayoutKey(LogicalKeyboardKey.keyF, PhysicalKeyboardKey.keyF, meta: true):
        OpenSearchIntent(),
    LayoutKey(
      LogicalKeyboardKey.digit1,
      PhysicalKeyboardKey.digit1,
      meta: true,
    ): OpenTabIntent(
      0,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit2,
      PhysicalKeyboardKey.digit2,
      meta: true,
    ): OpenTabIntent(
      1,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit3,
      PhysicalKeyboardKey.digit3,
      meta: true,
    ): OpenTabIntent(
      2,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit4,
      PhysicalKeyboardKey.digit4,
      meta: true,
    ): OpenTabIntent(
      3,
    ),
    LayoutKey(
      LogicalKeyboardKey.digit5,
      PhysicalKeyboardKey.digit5,
      meta: true,
    ): OpenTabIntent(
      4,
    ),
    LayoutKey(LogicalKeyboardKey.comma, PhysicalKeyboardKey.comma, meta: true):
        OpenTabIntent(4),
    // Back in both directions: browsers keep ⌘← and ⌘[ in Arabic too.
    SingleActivator(LogicalKeyboardKey.arrowLeft, meta: true): GoBackIntent(),
    LayoutKey(
      LogicalKeyboardKey.bracketLeft,
      PhysicalKeyboardKey.bracketLeft,
      meta: true,
    ): GoBackIntent(),
    LayoutKey(LogicalKeyboardKey.keyR, PhysicalKeyboardKey.keyR, meta: true):
        _TypingRetryIntent(),
  };

  /// Marks [child] as the top bar, where Tab starts (the bar, then the
  /// page, docs/DESKTOP.md K4). Outside [DesktopKeys], or off desktop,
  /// [child].
  static Widget bar({required Widget child}) => Builder(
    builder: (context) {
      final node = context
          .dependOnInheritedWidgetOfExactType<_BarScope>()
          ?.node;
      if (node == null) return child;
      return Focus(focusNode: node, skipTraversal: true, child: child);
    },
  );

  /// Marks [child] as the page under the bar.
  static Widget page({required Widget child}) => Builder(
    builder: (context) {
      final node = context
          .dependOnInheritedWidgetOfExactType<_BarScope>()
          ?.page;
      if (node == null) return child;
      return Focus(focusNode: node, skipTraversal: true, child: child);
    },
  );

  /// Before a tab switch: if the focus is in the page, which is about to
  /// hide, it moves to the page area itself. Otherwise Flutter hands it to
  /// whatever had it last outside the page, such as a bar tab Tab went
  /// through long before, and a ring shows there. Tab then starts at the
  /// bar. A bar tab with the focus (Enter on it) keeps it.
  static void leavePage(BuildContext context) {
    final page = context.getInheritedWidgetOfExactType<_BarScope>()?.page;
    if (page != null) _leave(page);
  }

  static void _leave(FocusNode page) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && focus.ancestors.contains(page)) page.requestFocus();
  }

  /// Whether a text field has the focus.
  static bool get typing {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  State<DesktopKeys> createState() => _DesktopKeysState();
}

class _DesktopKeysState extends State<DesktopKeys> {
  final _bar = FocusNode(debugLabel: 'bar', skipTraversal: true);

  /// Inside the tabs, under the keys: the focus when nothing else has it.
  final _anchor = FocusNode(debugLabel: 'tabs', skipTraversal: true);

  /// Nothing to start from: a page or tab, not one of its items.
  bool get _nothingFocused {
    final focus = FocusManager.instance.primaryFocus;
    return focus == null || focus is FocusScopeNode || focus.skipTraversal;
  }

  final _page = FocusNode(debugLabel: 'page', skipTraversal: true);

  List<FocusNode> get _barStops => _bar.traversalDescendants.toList();

  void _leavePage() => DesktopKeys._leave(_page);

  /// Changes tab once the tooltip under the mouse, if any, has faded out.
  /// Hidden with its tab, its fade would never end, and Flutter gives Esc
  /// to an open tooltip before anything else: Esc would do nothing from
  /// then on.
  void _afterTooltips(VoidCallback go) {
    if (!Tooltip.dismissAllToolTips()) return go();
    _tooltips?.cancel();
    _tooltips = Timer(const Duration(milliseconds: 120), go);
  }

  Timer? _tooltips;

  /// Nothing in the page to stop on but the page itself.
  bool get _pageEmpty =>
      _page.traversalDescendants.every((n) => n is FocusScopeNode);

  /// Where Tab (or Shift+Tab) goes instead of Flutter's next, if anywhere.
  FocusNode? _tabTarget(bool forward) {
    final tabs = _barStops;
    if (tabs.isEmpty) return null;
    final focus = FocusManager.instance.primaryFocus;
    if (forward && _nothingFocused) return tabs.first;
    if (!_pageEmpty) return null;
    if (forward && focus == tabs.last) return tabs.first;
    if (!forward && focus == tabs.first) return tabs.last;
    return null;
  }

  @override
  void initState() {
    super.initState();
    if (!isDesktop) return;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addListener(_onFocus);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    _tooltips?.cancel();
    _bar.dispose();
    _page.dispose();
    _anchor.dispose();
    if (isDesktop) {
      FocusManager.instance.removeListener(_onFocus);
      HardwareKeyboard.instance.removeHandler(_onKey);
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic;
    }
    super.dispose();
  }

  /// Showing a tab again hides the one before, and the focus in it falls
  /// to the page around the tabs, above the keys: none would work. Back
  /// inside, then. A dialog or the player takes the focus elsewhere, not
  /// above, and keeps it.
  void _onFocus() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || !_anchor.ancestors.contains(focus)) return;
    scheduleMicrotask(() {
      if (mounted && FocusManager.instance.primaryFocus == focus) {
        _anchor.requestFocus();
      }
    });
  }

  /// A key press (not Shift or Ctrl alone): the keyboard's rings show.
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        !_modifiers.contains(
          event.logicalKey.synonyms.firstOrNull ?? event.logicalKey,
        )) {
      _set(FocusHighlightStrategy.alwaysTraditional);
    }
    return false;
  }

  /// A click or a touch: they hide.
  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _set(FocusHighlightStrategy.alwaysTouch);
  }

  void _set(FocusHighlightStrategy strategy) {
    if (FocusManager.instance.highlightStrategy != strategy) {
      FocusManager.instance.highlightStrategy = strategy;
    }
  }

  static final _modifiers = {
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
  };

  bool get typing => DesktopKeys.typing;

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    final onBack = widget.onBack;
    final onSearch = widget.onSearch;
    final onTab = widget.onTab;
    if (!isDesktop) return child;
    return Shortcuts(
      shortcuts: DesktopKeys.shortcuts,
      child: Actions(
        actions: {
          GoBackIntent: _Action<GoBackIntent>(
            (intent) {
              if (intent.escape && typing) {
                FocusManager.instance.primaryFocus?.unfocus();
              } else {
                onBack();
              }
            },
            // Leave ⌘← / Alt+← to text editing (line start / word left) while
            // typing.
            enabled: (intent) => intent.escape || !typing,
          ),
          OpenSearchIntent: _Action<OpenSearchIntent>(
            (_) => _afterTooltips(onSearch),
            enabled: (intent) => !(intent.slash && typing),
          ),
          OpenTabIntent: _Action<OpenTabIntent>(
            (intent) => _afterTooltips(() {
              _leavePage();
              onTab(intent.index);
            }),
          ),
          _TabIntent: _Action<_TabIntent>(
            (intent) => _tabTarget(intent.forward)?.requestFocus(),
            enabled: (intent) => _tabTarget(intent.forward) != null,
          ),
          // Nothing to try again: the key goes on (to a text field).
          RetryIntent: _Action<RetryIntent>(
            (_) => ErrorView.retryVisible(),
            enabled: (_) => ErrorView.anyVisible,
          ),
          _TypingRetryIntent: _Action<_TypingRetryIntent>(
            (_) => ErrorView.retryVisible(),
            enabled: (_) => !typing && ErrorView.anyVisible,
          ),
        },
        // Something in the tabs has the focus from the start, so the keys
        // work before anything was clicked.
        child: _BarScope(
          node: _bar,
          page: _page,
          child: Focus(focusNode: _anchor, autofocus: true, child: child),
        ),
      ),
    );
  }
}

/// Ctrl+R / ⌘R: as F5, but never while typing (a reflex there must not
/// reload the page under the text).
class _TypingRetryIntent extends Intent {
  const _TypingRetryIntent();
}

class _Action<T extends Intent> extends Action<T> {
  _Action(this._onInvoke, {bool Function(T intent)? enabled})
    : _enabled = enabled ?? _always;

  final void Function(T intent) _onInvoke;
  final bool Function(T intent) _enabled;

  static bool _always(Intent _) => true;

  @override
  bool isEnabled(T intent) => _enabled(intent);

  @override
  Object? invoke(T intent) {
    _onInvoke(intent);
    return null;
  }
}

class _BarScope extends InheritedWidget {
  const _BarScope({
    required this.node,
    required this.page,
    required super.child,
  });

  final FocusNode node;
  final FocusNode page;

  @override
  bool updateShouldNotify(_BarScope old) =>
      node != old.node || page != old.page;
}
