import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../theme/marquee_colors.dart';
import '../theme/marquee_theme.dart';
import 'pressable.dart';

/// How far the mouse moves with its button down before a row scrolls
/// instead of taking the click (docs/DESKTOP.md §5.3). Flutter's own slop
/// for a mouse is 1 px, so a click that wobbled a pixel would scroll the row
/// and never open the poster. 8 is GTK's drag threshold.
const mouseDragSlop = 8.0;

/// How long an arrow takes to move a row a page.
const _pageDuration = Duration(milliseconds: 250);

/// A horizontal list that works with a mouse (docs/DESKTOP.md §5.3,
/// decision 3). On Linux and Windows, while the mouse is over the row, round
/// ‹ › arrows show at its start and end edges and move it a page; an arrow
/// hides at its end of the list. The mouse can drag the row too. The plain
/// wheel still scrolls the page; Shift+wheel and trackpads scroll the row,
/// as Flutter's lists do. Phones get [builder]'s list as it is.
///
/// [builder] builds the list and must give it the controller.
class DesktopRowScroller extends StatefulWidget {
  const DesktopRowScroller({
    super.key,
    required this.builder,
    this.itemExtent,
    this.spacing = 0,
    this.padding = 0,
    this.arrowCenter,
    this.arrowSize = 40,
    this.arrowInset = MarqueeSpace.xs,
    this.backdrop,
  });

  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  /// Every item's width, when they are all the same: an arrow then moves by
  /// the items that are fully in view, and leaves the next one lined up with
  /// [padding]. Without it, an arrow moves by the view less its two arrows.
  final double? itemExtent;

  /// The gap between items, with [itemExtent].
  final double spacing;

  /// The list's padding at each end (the gutter, in a row that runs to the
  /// window's edges).
  final double padding;

  /// The arrows' centre, from the top of the list. By default the middle;
  /// a poster row centres them on the posters, not the titles under them.
  final double? arrowCenter;

  final double arrowSize;

  /// From the list's edge to an arrow.
  final double arrowInset;

  /// A solid band of this colour (the page's own) behind each arrow, out to
  /// the list's edge, for a list that stops at the gutter: the items it
  /// covers end cleanly at the band instead of peeking round the arrow.
  final Color? backdrop;

  @override
  State<DesktopRowScroller> createState() => _DesktopRowScrollerState();
}

class _DesktopRowScrollerState extends State<DesktopRowScroller> {
  final _controller = ScrollController();
  bool _hovered = false;

  /// Which arrows show. A notifier, not state: the mouse coming and going
  /// rebuilds the two arrows, never the row (docs/DESKTOP.md rule 4).
  final _shown = ValueNotifier((back: false, forward: false));

  /// Where a running arrow move ends, so a second click goes a page further.
  double? _target;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_check);
  }

  @override
  void dispose() {
    _controller.dispose();
    _shown.dispose();
    super.dispose();
  }

  /// Shows the arrows while the mouse is over the row, each one only while
  /// there's more of the row its way. Runs as the row scrolls or its
  /// contents change; the arrows rebuild only when one flips.
  void _check() {
    var back = false;
    var forward = false;
    if (_hovered && _controller.hasClients) {
      final p = _controller.position;
      if (p.hasContentDimensions && p.hasPixels) {
        back = p.pixels > p.minScrollExtent + 0.5;
        forward = p.pixels < p.maxScrollExtent - 0.5;
      }
    }
    _shown.value = (back: back, forward: forward);
  }

  void _hover(bool on) {
    _hovered = on;
    _check();
  }

  /// Moves a page towards the end (+1) or the start (-1).
  void _page(int direction) {
    if (!_controller.hasClients) return;
    final p = _controller.position;
    final from = _target ?? p.pixels;
    final extent = widget.itemExtent;
    double to;
    if (extent != null) {
      final stride = extent + widget.spacing;
      final visible = p.viewportDimension - 2 * widget.padding;
      final whole = math.max(1, ((visible + widget.spacing) / stride).floor());
      to = ((from / stride).round() + direction * whole) * stride;
    } else {
      final step =
          p.viewportDimension - 2 * (widget.arrowInset + widget.arrowSize);
      to = from + direction * math.max(step, p.viewportDimension / 2);
    }
    to = to.clamp(p.minScrollExtent, p.maxScrollExtent);
    if (to == p.pixels) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _target = null;
      _controller.jumpTo(to);
      return;
    }
    _target = to;
    unawaited(
      _controller
          .animateTo(to, duration: _pageDuration, curve: Curves.easeOut)
          .whenComplete(() {
            if (_target == to) _target = null;
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        if (n.depth == 0) _check();
        return false;
      },
      child: widget.builder(context, _controller),
    );
    if (!isDesktop) return list;
    return MouseRegion(
      onEnter: (_) => _hover(true),
      onExit: (_) => _hover(false),
      child: LayoutBuilder(
        builder: (context, box) {
          // A row is a fixed height; without one, the arrows sit at the top.
          final height = box.hasBoundedHeight
              ? box.maxHeight
              : widget.arrowSize;
          final size = math.min(widget.arrowSize, height);
          final center = widget.arrowCenter ?? height / 2;
          final lowest = height > size ? height - size : 0.0;
          final top = (center - size / 2).clamp(0.0, lowest);
          Widget arrow({required bool back}) {
            Widget child = _Arrow(
              back: back,
              size: size,
              onPressed: () => _page(back ? -1 : 1),
            );
            if (widget.backdrop case final colour?) {
              child = ColoredBox(
                color: colour,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: back ? widget.arrowInset : MarqueeSpace.s,
                    end: back ? MarqueeSpace.s : widget.arrowInset,
                  ),
                  child: Center(child: child),
                ),
              );
            }
            // A hidden arrow takes no clicks and no hover: the poster
            // under it does.
            child = ValueListenableBuilder(
              valueListenable: _shown,
              builder: (context, shown, child) {
                final on = back ? shown.back : shown.forward;
                return IgnorePointer(
                  ignoring: !on,
                  child: AnimatedOpacity(
                    opacity: on ? 1 : 0,
                    duration: stateDuration(context),
                    curve: Curves.easeOut,
                    child: child,
                  ),
                );
              },
              child: child,
            );
            final band = widget.backdrop != null;
            return PositionedDirectional(
              start: back ? (band ? 0 : widget.arrowInset) : null,
              end: back ? null : (band ? 0 : widget.arrowInset),
              top: band ? 0 : top,
              bottom: band ? 0 : null,
              child: child,
            );
          }

          return Stack(
            children: [
              MouseDragScroll(controller: _controller, child: list),
              arrow(back: true),
              arrow(back: false),
            ],
          );
        },
      ),
    );
  }
}

/// A round ‹ or › button in the icon-button style (DESIGN.md §5): `booth`
/// fill, `velvet` border, the hand cursor. It mirrors in RTL, so ‹ always
/// sits at the start and points there. The mouse's alone: Tab skips it and
/// screen readers scroll the list itself.
class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.back,
    required this.size,
    required this.onPressed,
  });

  final bool back;
  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    child: ExcludeSemantics(
      child: IconButton(
        onPressed: onPressed,
        style:
            marqueeIconButtonStyle(
              palette: context.palette,
              fill: context.palette.booth,
              border: context.palette.velvet,
              fixedSize: Size.square(size),
            ).copyWith(
              minimumSize: WidgetStatePropertyAll(Size.square(size)),
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            ),
        icon: Icon(back ? Icons.chevron_left : Icons.chevron_right, size: 22),
      ),
    ),
  );
}

/// Lets the mouse drag the scrollable that [controller] drives, past
/// [mouseDragSlop], with the grabbing cursor while it does. A click that
/// moves less stays a click. Touch, trackpads and the wheel are left to the
/// scrollable itself.
class MouseDragScroll extends StatefulWidget {
  const MouseDragScroll({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  @override
  State<MouseDragScroll> createState() => _MouseDragScrollState();
}

class _MouseDragScrollState extends State<MouseDragScroll> {
  Drag? _drag;
  ScrollHoldController? _hold;
  bool _dragging = false;

  ScrollPosition? get _position =>
      widget.controller.hasClients ? widget.controller.position : null;

  // As Scrollable does for a finger: the button down stops a moving row,
  // and a drag takes it over from there.
  void _down(DragDownDetails details) {
    _hold = _position?.hold(() => _hold = null);
  }

  void _start(DragStartDetails details) {
    final position = _position;
    if (position == null) return;
    _drag = position.drag(details, () => _drag = null);
    setState(() => _dragging = true);
  }

  void _update(DragUpdateDetails details) => _drag?.update(details);

  void _end(DragEndDetails details) {
    _drag?.end(details);
    _stopped();
  }

  void _cancel() {
    _hold?.cancel();
    _drag?.cancel();
    _stopped();
  }

  void _stopped() {
    _hold = null;
    _drag = null;
    if (_dragging && mounted) setState(() => _dragging = false);
  }

  @override
  void dispose() {
    _hold?.cancel();
    _drag?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      RawGestureDetector(
        gestures: {
          _MouseDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_MouseDragRecognizer>(
                _MouseDragRecognizer.new,
                (r) => r
                  ..onDown = _down
                  ..onStart = _start
                  ..onUpdate = _update
                  ..onEnd = _end
                  ..onCancel = _cancel,
              ),
        },
        child: widget.child,
      ),
      // Over everything while dragging: the grabbing hand, and no poster
      // lights up as it passes under the pointer.
      if (_dragging)
        const Positioned.fill(
          child: MouseRegion(cursor: SystemMouseCursors.grabbing),
        ),
    ],
  );
}

/// A horizontal drag for the mouse only, with [mouseDragSlop].
class _MouseDragRecognizer extends HorizontalDragGestureRecognizer {
  _MouseDragRecognizer() : super(supportedDevices: {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > mouseDragSlop;
}
