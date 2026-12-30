part of '../player_controller.dart';

/// Recovery (PLAYER.md §6): [PlayerController] watches that playback moves,
/// opens the stream again when it doesn't, and goes down a quality when that
/// doesn't help.
mixin _Recovery on _PlayerCore {
  int get _retriesBeforeLowering => engine.retriesFailedOpens
      ? PlayerController.retriesBeforeLoweringSelfRetrying
      : PlayerController.retriesBeforeLowering;

  int _saveTicks = 0;

  /// Seconds played, for the memory line after a minute (MEMORY.md §4.5).
  int _playedSeconds = 0;

  Duration _lastTickPosition = Duration.zero;

  void _tick() {
    if (_recovering || !ref.mounted) return;
    if (state.playing && state.phase == PlayerPhase.ready) {
      if (++_playedSeconds == 60) MemoryLog.note('after 60 s of playback');
      if (++_saveTicks >= PlayerController.saveEverySeconds) {
        _saveTicks = 0;
        saveProgress();
      }
    }
    final phase = state.phase;
    // A file opened paused (a quality switch while paused) never moves, so
    // it isn't watched; its open errors still trigger recovery.
    final expectsProgress =
        !_userPaused &&
        ((phase == PlayerPhase.loading && state.quality != null) ||
            phase == PlayerPhase.ready);
    final p = position.value;
    if (!expectsProgress || p != _lastTickPosition) {
      _stallTicks = 0;
    } else {
      _stallTicks++;
    }
    _lastTickPosition = p;
    final limit = phase == PlayerPhase.loading
        ? PlayerController.stallLimitLoading
        : PlayerController.stallLimitPlaying;
    if (_stallTicks >= limit) {
      _stallTicks = 0;
      unawaited(_recover('stalled'));
    }
  }

  /// The device can't decode this quality (4K on some phones), or no node
  /// serves it ([why]): the next one down, at the same place, for the rest
  /// of the session. `false` when there's none lower; then the usual
  /// recovery runs, and fails.
  bool _lowerQuality({QualityDrop why = QualityDrop.decoder}) {
    final current = state.quality;
    if (current == null) return false;
    // Streams are sorted highest first.
    final sources = state.sources;
    final i = sources.indexWhere((s) => s.url == current.url);
    if (i < 0 || i + 1 >= sources.length) return false;
    final lower = sources[i + 1];
    // selectQuality sets the new quality at once; the note needs both.
    final opening = selectQuality(lower);
    state = state.copyWith(loweredFrom: current, loweredWhy: why);
    unawaited(opening);
    return true;
  }

  Future<void> _recover(String why) async {
    if (_recovering || !ref.mounted) return;
    _log('recover ($why), attempt ${_attempt + 1}');
    CrashReports.note(ReportNote.recover, number: _attempt + 1);
    if (state.phase == PlayerPhase.failed || state.phase == PlayerPhase.ended) {
      return;
    }
    // This quality had its retries: the next lower one, if there is one.
    final from = state.quality;
    final lowering =
        _attempt >= _retriesBeforeLowering &&
        nextQualityDown(state.sources, from) != null;
    if (!lowering && _attempt >= PlayerController.recoveryDelays.length) {
      _fail(PlayerFailure.playback);
      return;
    }
    final session = _session;
    _recovering = true;
    final at = _resumeAt;
    state = state.copyWith(phase: PlayerPhase.recovering);
    if (lowering) {
      // Opened at once (this quality just had its last try), and the lower
      // one gets the same retries.
      _attempt = 0;
    } else {
      await Future<void>.delayed(PlayerController.recoveryDelays[_attempt++]);
    }
    if (!_isCurrent(session)) return;

    // Any open failure may be an expired URL (mpv doesn't say), so always
    // get fresh ones. A downloaded file is simply opened again.
    final List<VideoSource> sources;
    try {
      sources = _local
          ? state.sources
          : await _repo.streams(state.videoId, fresh: true);
    } on Object catch (e) {
      if (_isCurrent(session)) _fail(e);
      return;
    }
    if (!_isCurrent(session)) return;
    if (sources.isEmpty) {
      _fail(PlayerFailure.unavailable);
      return;
    }
    final height =
        state.quality?.height ??
        ref.read(settingsProvider).defaultQuality.height;
    final lower = lowering ? nextQualityDown(sources, from) : null;
    final quality = lower ?? pickQuality(sources, height);
    if (lower != null) {
      _log('lowering ${from!.label} to ${lower.label} after its retries');
      // The rest of the session (and the next episode) stays down here.
      _chosenHeight = lower.height;
    }
    state = state.copyWith(
      sources: sources,
      quality: quality,
      phase: PlayerPhase.loading,
      loweredFrom: lower != null ? from : null,
      loweredWhy: lower != null ? QualityDrop.stream : null,
    );
    _recoveredAt = at;
    _recovering = false;
    await _openCurrent(session, start: at);
  }
}
