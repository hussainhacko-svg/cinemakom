import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';

/// What a [Pressable] is doing now (docs/DESKTOP.md §4).
typedef PressStates = ({bool hovered, bool pressed, bool focused});

/// How long a state change takes (DESIGN.md §3): 150 ms, none with
/// `disableAnimations`. Use with [Curves.easeOut].
Duration stateDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 150);

/// The one clickable widget for cards and rows (docs/DESKTOP.md §5.1).
///
/// [builder] draws the look for the current [PressStates]: hovered and
/// pressed only ever come from a mouse on desktop, and focused only while
/// the keyboard drives the focus (never after a click). On desktop it shows
/// the click cursor and no ripple (the theme's `NoSplash`); phones keep
/// their ripple, clipped to [borderRadius].
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.builder,
    this.label,
    this.borderRadius,
    this.focusable = true,
  });

  final VoidCallback? onTap;
  final Widget Function(BuildContext context, PressStates states) builder;

  /// The button's semantic label. Null keeps the child's own semantics.
  final String? label;
  final BorderRadius? borderRadius;

  /// False for things Tab should skip (the hero's bulbs).
  final bool focusable;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    super.dispose();
  }

  void _onHighlightMode(FocusHighlightMode _) {
    if (_hasFocus) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktop;
    final states = (
      hovered: desktop && _hovered,
      pressed: desktop && _pressed,
      focused:
          _hasFocus &&
          FocusManager.instance.highlightMode == FocusHighlightMode.traditional,
    );
    final ink = InkWell(
      onTap: widget.onTap,
      onHover: (h) {
        if (h != _hovered) setState(() => _hovered = h);
      },
      onHighlightChanged: (p) {
        if (p != _pressed) setState(() => _pressed = p);
      },
      onFocusChange: (f) => setState(() => _hasFocus = f),
      canRequestFocus: widget.focusable,
      mouseCursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      borderRadius: widget.borderRadius,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: widget.builder(context, states),
    );
    final label = widget.label;
    if (label == null) return ink;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: ink,
    );
  }
}
