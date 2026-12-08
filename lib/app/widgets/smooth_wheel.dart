import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

/// A mouse wheel that glides (docs/DESKTOP.md §8.11, owner 2026-12-08).
///
/// Flutter moves a list by the whole notch at once (`pointerScroll`), so a
/// wheel scrolls in jumps while a finger or a touchpad glides. This keeps
/// Flutter's choice of what scrolls and how far (nested lists, Shift for
/// sideways, the ends, a page's snapping) and changes only the motion: the
/// list goes back to where it was and glides to where the notch put it, as
/// browsers do. Notches that come while it glides add up: it glides on to
/// their sum, never losing distance.
///
/// Only a mouse's wheel: a touchpad scrolls by its own gestures (drags) and
/// keeps them. Anything else that listens to the wheel (the player's
/// volume) gets the event as before.
class SmoothWheel extends StatefulWidget {
  const SmoothWheel({super.key, required this.child});

  final Widget child;

  /// How fast a glide closes in: the time constant of its exponential
  /// approach. A notch is 95 % there in three of these (about 120 ms) and
  /// done in five; it starts at full speed, so the wheel never feels late.
  static const settle = Duration(milliseconds: 40);

  @override
  State<SmoothWheel> createState() => _SmoothWheelState();
}

/// Where a list was before the wheel moved it, and how far the wheel moved
/// it, while one batch of pointer events is handled.
class _Move {
  _Move(this.from, this.delta);

  final double from;
  double delta;
}

class _SmoothWheelState extends State<SmoothWheel> {
  /// A mouse wheel event is being handled: the scrolls it causes are
  /// turned into glides once it's done.
  bool _wheel = false;

  /// The targets of the glides under way when the event came: a notch adds
  /// to them, not to where the list is now.
  Map<ScrollPosition, double> _carry = const {};

  final _moves = <ScrollPositionWithSingleContext, _Move>{};

  /// This listener is above every page, so it sees the event before
  /// Flutter hands it to the list that takes it (the binding does that
  /// last, after every listener).
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.kind != PointerDeviceKind.mouse) {
      return;
    }
    if (_wheel) return;
    _wheel = true;
    _carry = {for (final g in _Glide.live.values) g.position: g.target};
    // After the whole batch of events, before the next frame.
    scheduleMicrotask(_glide);
  }

  bool _onScroll(ScrollUpdateNotification n) {
    if (!_wheel || n.dragDetails != null) return false;
    final delta = n.scrollDelta ?? 0;
    final context = n.context;
    if (delta == 0 || context == null) return false;
    final position = Scrollable.maybeOf(context)?.position;
    if (position is! ScrollPositionWithSingleContext) return false;
    final move = _moves[position];
    if (move == null) {
      _moves[position] = _Move(n.metrics.pixels - delta, delta);
    } else {
      move.delta += delta;
    }
    return false;
  }

  void _glide() {
    _wheel = false;
    final moves = Map.of(_moves);
    final carry = _carry;
    _moves.clear();
    _carry = const {};
    for (final MapEntry(key: position, value: move) in moves.entries) {
      if (!position.hasContentDimensions) continue;
      final target = clampDouble(
        (carry[position] ?? move.from) + move.delta,
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      // No frame has shown the jump yet: back to where it was, then glide.
      position.jumpTo(move.from);
      if (target != move.from) {
        position.beginActivity(_Glide(position, target));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _onSignal,
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      child: widget.child,
    ),
  );
}

/// A list gliding to [target]: each frame it covers the same share of
/// what's left (see [SmoothWheel.settle]). Unlike Flutter's animations it
/// doesn't block the pointer, so hover keeps working while it moves. A drag,
/// a click on the scroll bar or a key replaces it.
class _Glide extends ScrollActivity {
  _Glide(ScrollPositionWithSingleContext position, this.target)
    : position = position,
      super(position) {
    live[position] = this;
    _ticker = position.context.vsync.createTicker(_tick)..start();
  }

  /// The glides under way, by list.
  static final live = <ScrollPosition, _Glide>{};

  final ScrollPositionWithSingleContext position;
  double target;
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _velocity = 0;

  void _tick(Duration elapsed) {
    final dt =
        (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = elapsed;
    final goal = clampDouble(
      target,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final left = goal - position.pixels;
    final tau =
        SmoothWheel.settle.inMicroseconds / Duration.microsecondsPerSecond;
    final step = left.abs() < 0.5 ? left : left * (1 - math.exp(-dt / tau));
    if (dt > 0) _velocity = step / dt;
    if (step != 0 && delegate.setPixels(position.pixels + step) != 0) {
      delegate.goBallistic(0); // Ran into an end.
      return;
    }
    if (position.pixels == goal) {
      _velocity = 0;
      // Settles a page view on its page, else just stops.
      delegate.goBallistic(0);
    }
  }

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => _velocity;

  @override
  void dispose() {
    if (identical(live[position], this)) live.remove(position);
    _ticker.dispose();
    super.dispose();
  }
}
