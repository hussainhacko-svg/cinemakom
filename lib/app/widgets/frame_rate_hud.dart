import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../../core/diagnostics/event_log.dart';
import '../l10n/app_localizations.dart';
import '../shell/nav_layout.dart';
import '../theme/marquee_colors.dart';
import '../theme/marquee_text.dart';

/// The frame rate over every page, while Settings → Help → "Frame rate on
/// screen" is on (docs/DESKTOP.md §8.11): to check how smooth the app is
/// on a given machine.
///
/// It reads the engine's own frame times (`FrameTiming`), so it costs
/// nothing per frame and shows what the app drew, not what the screen
/// showed. A run of frames with less than [_pause] between them is one
/// *burst* (a scroll, a glide, an animation); the panel shows the current
/// or the last one: its frames per second, how far apart the frames were
/// (a *late* frame came more than half a frame after it should have), the
/// longest build and raster, and what the mouse wheel sent during it. Each
/// burst is also one line in the activity log (`perf`). When nothing
/// moves, nothing is drawn: a panel update is a frame of its own, alone,
/// and a burst needs [_least] frames.
class FrameRateHud extends StatefulWidget {
  const FrameRateHud({super.key, required this.show, required this.child});

  final bool show;
  final Widget child;

  /// Now, in microseconds on the clock of the engine's frame times (the
  /// system's monotonic clock), so a wheel event can be put in its burst.
  /// Frame times come in batches (every second in release builds), after
  /// the events.
  @visibleForTesting
  static int Function() now = () => Timeline.now;

  @override
  State<FrameRateHud> createState() => _FrameRateHudState();
}

/// Frames further apart than this belong to different bursts.
const _pause = Duration(milliseconds: 250);

/// A burst ends when no frame has come for this long. More than the
/// engine's batching of frame times (every second in release builds).
const _quiet = Duration(milliseconds: 1500);

/// The fewest frames that count as a burst.
const _least = 3;

/// How often the panel follows a burst under way.
const _refresh = Duration(milliseconds: 250);

class _Frame {
  _Frame(FrameTiming t)
    : vsync = t.timestampInMicroseconds(FramePhase.vsyncStart),
      build = t.buildDuration.inMicroseconds,
      raster = t.rasterDuration.inMicroseconds;

  final int vsync;
  final int build;
  final int raster;
}

class _Wheel {
  _Wheel(this.at, this.arrived, this.delta);

  /// The device's time.
  final Duration at;

  /// When it came, on [FrameRateHud.now]'s clock.
  final int arrived;
  final double delta;
}

/// The wheel events of the burst [frames]: from a pause before its first
/// frame (the notch that started it) to its last.
List<_Wheel> _during(List<_Frame> frames, List<_Wheel> wheel) => [
  for (final w in wheel)
    if (w.arrived >= frames.first.vsync - _pause.inMicroseconds &&
        w.arrived <= frames.last.vsync)
      w,
];

/// One burst, ready to show.
class _Summary {
  factory _Summary(List<_Frame> frames, List<_Wheel> all, double refreshRate) =>
      _Summary._(frames, _during(frames, all), refreshRate);

  _Summary._(List<_Frame> frames, List<_Wheel> wheel, this.refreshRate)
    : count = frames.length,
      seconds = (frames.last.vsync - frames.first.vsync) / 1e6,
      gaps = [
        for (var i = 1; i < frames.length; i++)
          (frames[i].vsync - frames[i - 1].vsync) / 1000,
      ],
      build = frames.map((f) => f.build).reduce(_max) / 1000,
      raster = frames.map((f) => f.raster).reduce(_max) / 1000,
      wheelEvents = wheel.length,
      wheelDelta = wheel.isEmpty
          ? 0
          : wheel.map((w) => w.delta.abs()).reduce((a, b) => a + b) /
                wheel.length,
      wheelGaps = [
        for (var i = 1; i < wheel.length; i++)
          (wheel[i].at - wheel[i - 1].at).inMicroseconds / 1000,
      ]..sort();

  final int count;
  final double seconds;
  final List<double> gaps;
  final double build;
  final double raster;
  final double refreshRate;
  final int wheelEvents;
  final double wheelDelta;
  final List<double> wheelGaps;

  static int _max(int a, int b) => a > b ? a : b;

  double get fps => seconds > 0 ? (count - 1) / seconds : 0;

  List<double> get _sorted => [...gaps]..sort();

  double get typicalGap => _sorted[_sorted.length ~/ 2];

  double get longestGap => _sorted.last;

  /// Frames that came more than half a frame late.
  int get late => gaps.where((g) => g > typicalGap * 1.5).length;

  double get typicalWheelGap =>
      wheelGaps.isEmpty ? 0 : wheelGaps[wheelGaps.length ~/ 2];

  double get shortestWheelGap => wheelGaps.isEmpty ? 0 : wheelGaps.first;

  /// How often each frame gap (rounded to the millisecond) came, most
  /// common first: `17×45 33×2`.
  String get gapCounts {
    final counts = <int, int>{};
    for (final g in gaps) {
      counts.update(g.round(), (n) => n + 1, ifAbsent: () => 1);
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(6).map((e) => '${e.key}×${e.value}').join(' ');
  }

  String get logLine {
    String ms(double v) => v.toStringAsFixed(1);
    final wheel = wheelEvents == 0
        ? 'no wheel'
        : 'wheel $wheelEvents events of ${ms(wheelDelta)} px, '
              '${ms(typicalWheelGap)} ms apart (shortest '
              '${ms(shortestWheelGap)})';
    return '$count frames in ${seconds.toStringAsFixed(2)} s: '
        '${fps.toStringAsFixed(1)} fps (screen ${refreshRate.round()} Hz); '
        'gaps ms $gapCounts, $late late; build up to ${ms(build)} ms, '
        'raster up to ${ms(raster)} ms; $wheel';
  }
}

class _FrameRateHudState extends State<FrameRateHud> {
  final _frames = <_Frame>[];
  final _wheel = <_Wheel>[];
  _Summary? _shown;
  Timer? _end;
  DateTime _updated = DateTime(0);
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _listen(widget.show);
  }

  @override
  void didUpdateWidget(FrameRateHud old) {
    super.didUpdateWidget(old);
    if (old.show != widget.show) _listen(widget.show);
  }

  void _listen(bool on) {
    if (on == _listening) return;
    _listening = on;
    if (on) {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
    } else {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _end?.cancel();
      _frames.clear();
      _wheel.clear();
      _shown = null;
    }
  }

  @override
  void dispose() {
    _listen(false);
    super.dispose();
  }

  double get _refreshRate => View.of(context).display.refreshRate;

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted) return;
    for (final t in timings) {
      final frame = _Frame(t);
      if (_frames.isNotEmpty &&
          frame.vsync - _frames.last.vsync > _pause.inMicroseconds) {
        _finish();
      }
      _frames.add(frame);
    }
    _end?.cancel();
    _end = Timer(_quiet, _finish);
    final now = DateTime.now();
    if (_frames.length >= _least && now.difference(_updated) >= _refresh) {
      _updated = now;
      setState(() => _shown = _Summary(_frames, _wheel, _refreshRate));
    }
  }

  /// The burst is over: shown and logged, if it was one.
  void _finish() {
    _end?.cancel();
    if (_frames.length >= _least && mounted) {
      final summary = _Summary(_frames, _wheel, _refreshRate);
      logEvent('perf', summary.logLine);
      setState(() => _shown = summary);
    }
    _frames.clear();
    // Kept a while: the frame times of their burst may still be coming.
    final old = FrameRateHud.now() - const Duration(seconds: 10).inMicroseconds;
    _wheel.removeWhere((w) => w.arrived < old);
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final d = event.scrollDelta;
    _wheel.add(
      _Wheel(event.timeStamp, FrameRateHud.now(), d.dy != 0 ? d.dy : d.dx),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final narrow = MediaQuery.sizeOf(context).width < Breakpoints.wide;
    final padding = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerSignal: widget.show ? _onSignal : null,
          child: widget.child,
        ),
        if (widget.show)
          PositionedDirectional(
            end: MarqueeSpace.m,
            // Phones: under the status bar, clear of the floating tab bar.
            top: narrow ? padding.top + MarqueeSpace.s : null,
            bottom: narrow ? null : MarqueeSpace.m + padding.bottom,
            child: IgnorePointer(child: _Panel(shown)),
          ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel(this.summary);

  final _Summary? summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    const figures = [FontFeature.tabularFigures()];
    final small = text.caption.copyWith(
      color: MarqueeColors.creamSoft,
      fontFeatures: figures,
    );
    final s = summary;
    String ms(double v) => v.toStringAsFixed(1);
    final hz = View.of(context).display.refreshRate.round();
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: MarqueeColors.booth,
        borderRadius: BorderRadius.all(MarqueeRadius.thumb),
        border: Border.fromBorderSide(
          BorderSide(color: MarqueeColors.velvetStrong),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MarqueeSpace.m,
          vertical: MarqueeSpace.s,
        ),
        child: DefaultTextStyle(
          style: small,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s == null
                    ? l10n.frameRateWaiting(hz)
                    : l10n.frameRateFps(s.fps.toStringAsFixed(0), hz),
                style: text.label.copyWith(
                  color: MarqueeColors.bulb,
                  fontFeatures: figures,
                ),
              ),
              if (s != null) ...[
                Text(
                  l10n.frameRateGaps(
                    ms(s.typicalGap),
                    ms(s.longestGap),
                    s.late,
                  ),
                ),
                Text(l10n.frameRateWork(ms(s.build), ms(s.raster))),
                Text(
                  s.wheelEvents == 0
                      ? l10n.frameRateNoWheel
                      : l10n.frameRateWheel(
                          s.wheelEvents,
                          ms(s.wheelDelta),
                          ms(s.typicalWheelGap),
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
