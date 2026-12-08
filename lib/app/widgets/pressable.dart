import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../theme/marquee_colors.dart';
import 'context_menu.dart';

/// A [StateLayer]'s radius for a pill (a chip, a segment).
const pillRadius = BorderRadius.all(Radius.circular(999));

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
    this.surface,
    this.onLongPress,
    this.onSecondaryTap,
    this.menu,
    this.label,
    this.borderRadius,
    this.focusable = true,
    this.ripple = true,
    this.ownNode = true,
    this.autofocus = false,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// A right-click where there's no [menu] (a phone's mouse, or a
  /// [Pressable] without one).
  final VoidCallback? onSecondaryTap;

  /// Desktop: what a right-click shows at the pointer (docs/DESKTOP.md
  /// §5.7); the Menu key and Shift+F10 show it too, with its first row
  /// focused. Asked for when it opens, so the labels are current (Add to
  /// or Remove from favorites).
  final FutureOr<List<ContextMenuItem>> Function()? menu;

  final bool autofocus;
  final Widget Function(BuildContext context, PressStates states) builder;

  /// What the ink well sits on, built with the states too: a chip's
  /// [Material], whose one border changes colour ([chipBorder]). Drawing a
  /// second border over the chip's own makes a broken, dashed outline.
  final Widget Function(BuildContext context, PressStates states, Widget child)?
  surface;

  /// The button's semantic label, in place of the child's. Null reads the
  /// child's text instead.
  final String? label;

  /// Whether it is a button node of its own. Without one, a row's tap
  /// merges into its parent's node, with the section header above it
  /// ("GENERAL Language English"). False when the caller's own
  /// [Semantics] already describes it (a segment).
  final bool ownNode;
  final BorderRadius? borderRadius;

  /// False for things Tab should skip (the hero's bulbs).
  final bool focusable;

  /// False for things that never had a ripple on phones (the hero).
  final bool ripple;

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

  Future<void> _openMenu(Offset? at) async {
    final menu = widget.menu;
    if (menu == null) return;
    final byKey = at == null;
    final Offset position;
    if (at != null) {
      position = at;
    } else {
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      position = box.localToGlobal(box.size.center(Offset.zero));
    }
    final items = await menu();
    if (!mounted) return;
    await showContextMenu(
      context,
      position: position,
      items: items,
      focusFirst: byKey,
    );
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
    final menu = desktop && widget.menu != null;
    Widget inkWell = InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onSecondaryTap: menu ? null : widget.onSecondaryTap,
      onSecondaryTapUp: menu ? (d) => _openMenu(d.globalPosition) : null,
      autofocus: widget.autofocus,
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
      splashFactory: widget.ripple ? null : NoSplash.splashFactory,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: widget.builder(context, states),
    );
    if (menu) {
      inkWell = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
              _openMenu(null),
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
              _openMenu(null),
        },
        child: inkWell,
      );
    }
    final surface = widget.surface;
    final ink = surface == null ? inkWell : surface(context, states, inkWell);
    final label = widget.label;
    if (label == null) {
      if (!widget.ownNode) return ink;
      return Semantics(
        container: true,
        button: widget.onTap != null,
        child: ink,
      );
    }
    // excludeSemantics drops the ink well's tap and long-press actions with
    // its children's labels, so they're given here again: without them
    // TalkBack reads "button" but can't press it.
    return Semantics(
      button: widget.onTap != null,
      label: label,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      excludeSemantics: true,
      child: ink,
    );
  }
}

/// The look of a row, tile or chip in a [Pressable] (docs/DESKTOP.md §4):
/// [hoverColor] (default `boothRaised`) while hovered, [pressColor] (default
/// `velvet`) while held down, and a 2 px
/// `bulb` ring for the keyboard ([focusRing]: false when the [Pressable]'s
/// surface draws it, a chip's border).
///
/// It paints nothing in the normal state: the row's own colour stays on
/// the [Material] under the [Pressable], where phones draw their ripple.
class StateLayer extends StatelessWidget {
  const StateLayer({
    super.key,
    required this.states,
    required this.child,
    this.borderRadius = const BorderRadius.all(MarqueeRadius.card),
    this.hoverColor,
    this.pressColor,
    this.focusRing = true,
    this.constraints,
  });

  final PressStates states;
  final Widget child;
  final BorderRadius borderRadius;
  final Color? hoverColor;
  final Color? pressColor;
  final bool focusRing;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    final s = states;
    final palette = context.palette;
    final hover = hoverColor ?? palette.boothRaised;
    return AnimatedContainer(
      duration: stateDuration(context),
      curve: Curves.easeOut,
      constraints: constraints,
      decoration: BoxDecoration(
        color: s.pressed
            ? pressColor ?? palette.velvet
            : s.hovered
            ? hover
            : hover.withAlpha(0),
        borderRadius: borderRadius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(
          color: s.focused && focusRing
              ? palette.bulb
              : palette.bulb.withAlpha(0),
          width: 2,
        ),
      ),
      child: child,
    );
  }
}

/// A chip's one border (docs/DESKTOP.md §4): `cream` while hovered or held,
/// a 2 px `bulb` ring for the keyboard, else [normal].
BorderSide chipBorder(
  PressStates s,
  Color normal,
  MarqueePalette palette,
) => s.focused
    ? BorderSide(color: palette.bulb, width: 2)
    : s.hovered || s.pressed
    ? BorderSide(color: palette.cream)
    : BorderSide(color: normal);
