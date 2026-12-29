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

  /// Settings → Skip intros automatically: the ranges that play all the
  /// same, because they were skipped once or the user went back into them.
  /// Playing up to one from before its start makes it skip again.
  final _introsKept = <SkipRange>{};

  // ---------------------------------------------------------------------------
  // Skip intro (PLAYER.md §7.5)

  /// Follows the intro range under the playhead. Entering a range for the
  /// first time pins the button for [PlayerController.introPinnedFor].
  void _updateIntro() {
    final at = position.value;
    _introsKept.removeWhere((r) => at < r.start);
    final range = state.phase == PlayerPhase.ready
        ? state.introRanges.where((r) => r.contains(at)).firstOrNull
        : null;
    if (range != null && _introToSkip(at) != null) {
      _log('intro skipped by itself');
      // Not the user's jump: "Still watching?" must still come.
      unawaited(_seekTo(at));
      return;
    }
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

  /// Before the file opens: an intro where it would start is never loaded, so
  /// the video buffers once, not twice. Only where [_landing] hides the
  /// engine's first positions, which would look like the user going back.
  void _startPastIntro() {
    if (!ref.read(settingsProvider).skipIntros) return;
    final range = state.introRanges
        .where((r) => r.contains(_resumeAt))
        .firstOrNull;
    if (range == null ||
        range.end < PlayerController._landingFrom ||
        range.length > PlayerController._introToOpenPast ||
        !_introsKept.add(range)) {
      return;
    }
    _log('opens past the intro, at ${formatClock(range.end)}');
    _resumeAt = range.end;
    position.value = range.end;
  }

  /// The intro at [at] that Settings skips. Never one that runs to the end
  /// of the file: that would end the episode.
  SkipRange? _introToSkip(Duration at) {
    if (!ref.read(settingsProvider).skipIntros) return null;
    return state.introRanges
        .where(
          (r) =>
              r.contains(at) &&
              !_introsKept.contains(r) &&
              r.end < state.duration - PlayerController.endTolerance,
        )
        .firstOrNull;
  }

  /// The user went back to [at]: an intro there plays.
  void _keepIntroAt(Duration at) =>
      _introsKept.addAll(state.introRanges.where((r) => r.contains(at)));

  /// Jumps to the end of the intro under the playhead (Skip intro, S).
  Future<void> skipIntro() async {
    _log('skip intro');
    final range = state.intro;
    if (range == null) return;
    noteActivity();
    await _seekTo(range.end, exact: true);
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
