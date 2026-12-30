import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/scheduler.dart' show SchedulerBinding, Ticker;
import 'package:material_ui/material_ui.dart';

/// How a TV list moves when focus does (docs/TV.md §5.1 R10): a critically
/// damped spring from where the list is shown, at the speed it already has,
/// to where the focused item belongs. A press while it moves only changes
/// where it ends, so quick presses and a held arrow are one motion, not a
/// row of short ones (or, for a held arrow, jumps of a card at a time).
class TvGlide extends ScrollActivity {
  TvGlide._(this._position, this._target) : super(_position) {
    _live[_position] = this;
    _ticker = _position.context.vsync.createTicker(_tick)..start();
  }

  /// The spring's rate, per second: 90% of the way in 0.2 s, there in 0.35 s.
  static const _rate = 20.0;

  /// A frame's length on a TV, for the first one of a glide: it moves too.
  static const _frame = 1 / 60;

  /// A late frame moves the list at most two frames' worth: a short slowdown
  /// instead of a leap.
  static const _longestStep = 2 * _frame;

  static final _live = <ScrollPosition, TvGlide>{};

  final ScrollPositionWithSingleContext _position;
  double _target;
  double _speed = 0;
  Duration? _last;
  late final Ticker _ticker;

  /// Moves [position] to [target], or sends the glide under way there.
  static void to(ScrollPosition position, double target) {
    final end = clampDouble(
      target,
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final glide = _live[position];
    if (glide != null) {
      glide._target = end;
      return;
    }
    if ((end - position.pixels).abs() < 0.5) return;
    if (position is ScrollPositionWithSingleContext) {
      position.beginActivity(TvGlide._(position, end));
    } else {
      position.jumpTo(end);
    }
  }

  /// Whether a list along [axis] still has so far to go that another step of
  /// a held arrow would put the focused item off screen: the step waits for
  /// the next key repeat. Across, the repeats of a remote never get that far.
  static bool behind(Axis axis) => _live.values.any((g) {
    final position = g._position;
    final far = axis == Axis.horizontal ? 0.4 : 0.15;
    return position.axis == axis &&
        (g._target - position.pixels).abs() > position.viewportDimension * far;
  });

  void _tick(Duration _) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    _last = now;
    final dt = last == null
        ? _frame
        : math.min(
            (now - last).inMicroseconds / Duration.microsecondsPerSecond,
            _longestStep,
          );
    if (dt <= 0) return;
    final target = clampDouble(
      _target,
      _position.minScrollExtent,
      _position.maxScrollExtent,
    );
    final off = _position.pixels - target;
    final pull = _speed + _rate * off;
    final decay = math.exp(-_rate * dt);
    final left = (off + pull * dt) * decay;
    _speed = (_speed - _rate * pull * dt) * decay;
    final done = left.abs() < 0.5 && _speed.abs() < 20;
    if (delegate.setPixels(done ? target : target + left) != 0 || done) {
      delegate.goIdle();
    }
  }

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => _speed;

  @override
  void dispose() {
    if (identical(_live[_position], this)) _live.remove(_position);
    _ticker.dispose();
    super.dispose();
  }
}
