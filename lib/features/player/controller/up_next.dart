part of '../player_controller.dart';

/// Up next and Skip intro (PLAYER.md §7.7, §7.5): what [PlayerController]
/// offers by where the playhead is.
mixin _UpNext on _PlayerCore {
  /// Up next (PLAYER.md §7.7): Hide was pressed for this episode, the
  /// countdown to the next one, and the episodes started by it in a row.
  bool _upNextHidden = false;
  Timer? _countdown;
  int _autoEpisodes = 0;

  /// Skip intro (PLAYER.md §7.5): the ranges whose button was already
  /// pinned, and the timer that folds it into the controls.
  final _introsPinned = <SkipRange>{};
  Timer? _introTimer;

  // ---------------------------------------------------------------------------
  // Skip intro (PLAYER.md §7.5)

  /// Follows the intro range under the playhead. Entering a range for the
  /// first time pins the button for [PlayerController.introPinnedFor].
  void _updateIntro() {
    final at = position.value;
    final range = state.phase == PlayerPhase.ready
        ? state.introRanges.where((r) => r.contains(at)).firstOrNull
        : null;
    if (range == state.intro) return;
    _introTimer?.cancel();
    final pin = range != null && _introsPinned.add(range);
    state = state.copyWith(
      intro: range,
      clearIntro: range == null,
      introPinned: pin,
    );
    if (pin) {
      _introTimer = Timer(PlayerController.introPinnedFor, () {
        if (ref.mounted) state = state.copyWith(introPinned: false);
      });
    }
  }

  /// Jumps to the end of the intro under the playhead (Skip intro, S).
  Future<void> skipIntro() async {
    _log('skip intro');
    final range = state.intro;
    if (range != null) await seek(range.end, exact: true);
  }

  // ---------------------------------------------------------------------------
  // Up next (PLAYER.md §7.7)

  /// Shows the card from the "finished" point, runs the countdown in the
  /// last seconds while playing (or once the file ended), and hides both
  /// after a seek back. Without Cinemana, an episode that isn't the next one
  /// is only offered (docs/OFFLINE.md §4.7).
  void _updateUpNext() {
    if (state.upNext == UpNext.stillWatching) return;
    final phase = state.phase;
    final duration = state.duration;
    final at = position.value;
    final ended = phase == PlayerPhase.ended;
    final due =
        state.nextEpisode != null &&
        !_upNextHidden &&
        (ended || (phase == PlayerPhase.ready && upNextDue(at, duration)));
    if (!due) return _setUpNext(UpNext.none);
    final counting = ended || (state.playing && countdownDue(at, duration));
    _setUpNext(
      !counting
          ? UpNext.card
          : state.skipsToNext
          ? UpNext.offer
          : UpNext.countdown,
    );
  }

  void _setUpNext(UpNext upNext) {
    if (upNext == UpNext.countdown) {
      _countdown ??= Timer(upNextCountdown, _autoAdvance);
    } else {
      _countdown?.cancel();
      _countdown = null;
    }
    if (upNext != state.upNext) state = state.copyWith(upNext: upNext);
  }

  /// The countdown ran out: the next episode, unless enough of them
  /// started by themselves that it's time to ask "Still watching?".
  void _autoAdvance() {
    _countdown = null;
    final next = state.nextEpisode;
    if (next == null || !ref.mounted) return;
    saveProgress();
    if (_autoEpisodes >= autoEpisodesBeforeAsking) {
      _log('still watching? (paused)');
      _userPaused = true;
      unawaited(engine.pause());
      _setUpNext(UpNext.stillWatching);
      return;
    }
    _autoEpisodes++;
    _log('next episode ${next.id} by itself');
    unawaited(_load(next.id, episode: next));
  }

  /// Someone is there (a tap, a key, the mouse): "Still watching?" waits
  /// for [autoEpisodesBeforeAsking] more automatic episodes.
  @override
  void noteActivity() => _autoEpisodes = 0;

  /// Play now: the next episode at once.
  Future<void> playNext() async {
    final next = state.nextEpisode;
    if (next != null) await playEpisode(next);
  }

  /// Hide: no card and no countdown for this episode.
  void hideUpNext() {
    noteActivity();
    _upNextHidden = true;
    _setUpNext(UpNext.none);
  }
}
