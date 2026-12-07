import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';
import 'pressable.dart';

/// One row of a right-click menu.
class ContextMenuItem {
  const ContextMenuItem(this.label, this.onSelected);

  final String label;

  /// Runs once the menu has closed, so a dialog it opens comes on top.
  final VoidCallback onSelected;
}

/// A right-click menu at [position] (global), desktop only
/// (docs/DESKTOP.md §5.7): a `booth` panel, radius 16, with rows in the
/// list-row style (DESIGN.md §5). Its start corner is at the pointer (the
/// top-right one in Arabic); it opens the other way where there's no room.
/// [focusFirst] focuses the first row, for a menu opened from the keyboard.
/// Esc, a click outside or a choice closes it.
Future<void> showContextMenu(
  BuildContext context, {
  required Offset position,
  required List<ContextMenuItem> items,
  bool focusFirst = false,
}) async {
  if (items.isEmpty) return;
  final labels = MaterialLocalizations.of(context);
  final chosen = await Navigator.of(context, rootNavigator: true).push(
    _ContextMenuRoute(
      position: position,
      items: items,
      focusFirst: focusFirst,
      textDirection: Directionality.of(context),
      barrierLabel: labels.modalBarrierDismissLabel,
      menuLabel: labels.popupMenuLabel,
    ),
  );
  chosen?.onSelected();
}

class _ContextMenuRoute extends PopupRoute<ContextMenuItem> {
  _ContextMenuRoute({
    required this.position,
    required this.items,
    required this.focusFirst,
    required this.textDirection,
    required this.barrierLabel,
    required this.menuLabel,
  });

  final Offset position;
  final List<ContextMenuItem> items;
  final bool focusFirst;
  final TextDirection textDirection;
  final String menuLabel;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 100);

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => CustomSingleChildLayout(
    delegate: ContextMenuLayout(
      position: position,
      textDirection: textDirection,
    ),
    child: Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: menuLabel,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.palette.booth,
            border: Border.all(color: context.palette.velvet),
            borderRadius: const BorderRadius.all(MarqueeRadius.panel),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(MarqueeSpace.xs + 2),
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, item) in items.indexed)
                    _Row(item: item, autofocus: focusFirst && i == 0),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => MediaQuery.disableAnimationsOf(context)
      ? child
      : FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.autofocus});

  final ContextMenuItem item;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => Navigator.of(context).pop(item),
    autofocus: autofocus,
    borderRadius: const BorderRadius.all(MarqueeRadius.card),
    builder: (context, s) => StateLayer(
      states: s,
      constraints: const BoxConstraints(minHeight: 40),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: MarqueeSpace.m,
          vertical: MarqueeSpace.s,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: Text(item.label, style: MarqueeText.of(context).body),
        ),
      ),
    ),
  );
}

/// Where a right-click menu goes: its start corner at [position], flipped
/// to the other side of the pointer where it doesn't fit, and kept
/// [margin] inside the window.
@visibleForTesting
class ContextMenuLayout extends SingleChildLayoutDelegate {
  const ContextMenuLayout({
    required this.position,
    required this.textDirection,
  });

  static const margin = MarqueeSpace.s;
  static const minWidth = 200.0;
  static const maxWidth = 320.0;

  final Offset position;
  final TextDirection textDirection;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final widest = math.max(0.0, size.width - 2 * margin);
    return BoxConstraints(
      minWidth: math.min(minWidth, widest),
      maxWidth: math.min(maxWidth, widest),
      maxHeight: math.max(0.0, size.height - 2 * margin),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final child = childSize;
    final p = position;
    final right = size.width - margin;
    final bottom = size.height - margin;
    var x = switch (textDirection) {
      TextDirection.ltr =>
        p.dx + child.width > right ? p.dx - child.width : p.dx,
      TextDirection.rtl =>
        p.dx - child.width < margin ? p.dx : p.dx - child.width,
    };
    var y = p.dy + child.height > bottom ? p.dy - child.height : p.dy;
    x = x.clamp(margin, math.max(margin, right - child.width));
    y = y.clamp(margin, math.max(margin, bottom - child.height));
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(ContextMenuLayout old) =>
      position != old.position || textDirection != old.textDirection;
}
