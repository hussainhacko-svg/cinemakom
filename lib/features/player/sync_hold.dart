import 'dart:async';

/// A held Sync button, on the player's menu and the TV's panel (PLAYER.md
/// §7.2): a press is one [step]; held, it repeats, and after two seconds it
/// goes [bigStep] at a time.
class SyncHold {
  SyncHold(this._onStep);

  static const step = Duration(milliseconds: 100);
  static const bigStep = Duration(milliseconds: 500);

  static const _wait = Duration(milliseconds: 400);
  static const _every = Duration(milliseconds: 100);
  static const _stepsBeforeBig = 20;

  final void Function(Duration step) _onStep;
  Timer? _timer;
  int _steps = 0;

  /// The button went down. Nothing moves yet: a short press is the button's
  /// own.
  void start({required bool later}) {
    stop();
    void repeat() {
      final by = _steps++ < _stepsBeforeBig ? step : bigStep;
      _onStep(later ? by : -by);
    }

    _timer = Timer(_wait, () {
      repeat();
      _timer = Timer.periodic(_every, (_) => repeat());
    });
  }

  /// The button came up, or lost the press. True when it had repeated, so
  /// letting go isn't a press as well.
  bool stop() {
    _timer?.cancel();
    _timer = null;
    final repeated = _steps > 0;
    _steps = 0;
    return repeated;
  }
}
