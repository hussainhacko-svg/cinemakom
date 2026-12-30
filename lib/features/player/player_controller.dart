import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/diagnostics/crash_reports.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart' show VideoKind;
import '../../core/network/api_providers.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/cdn.dart';
import '../../core/network/reachability_providers.dart';
import '../../core/platform/platform_info.dart';
import '../../core/player/player_engine.dart';
import '../../core/storage/preferences.dart';
import '../../data/models/media_details.dart' show SkipRange;
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import '../../data/models/series_check.dart';
import '../../data/models/subtitle_choice.dart';
import '../../data/models/watch_progress.dart';
import '../../core/diagnostics/event_log.dart';
import '../../core/diagnostics/memory.dart';
import '../../data/repositories/downloads_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/media_repository.dart';
import 'player_engine_providers.dart';
import 'player_labels.dart' show formatClock;
import 'player_log.dart';
import 'player_state.dart';
import 'quality.dart';
import 'subtitle_direction.dart';
import 'subtitles.dart';
import 'up_next.dart';

part 'controller/core.dart';
part 'controller/loading.dart';
part 'controller/recovery.dart';
part 'controller/subtitles.dart';
part 'controller/up_next.dart';

/// One playback session: opened by the player screen, closed with it.
final playerControllerProvider = NotifierProvider.autoDispose
    .family<PlayerController, PlayerState, PlaybackRequest>(
      PlayerController.new,
    );

/// The playback session (docs/PLAYER.md §4 and §6). The UI calls the
/// intents (`togglePlay`, `seekBy`, `selectQuality`…); the controller also
/// recovers from stream failures by itself.
///
/// This file holds the session's start and end, what the engine reports and
/// the intents. The rest is in its parts, `controller/`: loading, recovery,
/// subtitles, and Up next with Skip intro.
class PlayerController extends _PlayerCore
    with _Subtitles, _UpNext, _Recovery, _Loading {
  PlayerController(super.request);

  /// A file "completes" this close to its duration, or it was a stream
  /// failure (a failed reconnect ends the file early, PLAYER.md §6).
  static const endTolerance = Duration(seconds: 5);

  /// Watchdog: no progress for this many seconds while playing, or while
  /// opening, means the stream is stuck.
  static const stallLimitPlaying = 15;
  static const stallLimitLoading = 20;

  /// Waits before each recovery attempt. After the last, playback fails.
  static const recoveryDelays = [
    Duration.zero,
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];

  /// Recoveries at one quality before the next lower one is tried: a file
  /// that keeps failing (the CDN answered 503 for one film's 4K and nothing
  /// else, 2026-12-07) gets this many fresh tries first. At the lowest
  /// quality every delay in [recoveryDelays] is used, then playback fails.
  static const retriesBeforeLowering = 3;

  /// The same, on an engine that retries a failed open itself
  /// ([PlayerEngine.retriesFailedOpens], ExoPlayer): one fresh URL more is
  /// still 8 requests for that quality, and 1080p comes after ~8 s, not ~20
  /// (the owner's decision, 2026-12-08).
  static const retriesBeforeLoweringSelfRetrying = 1;

  /// Playing this far past a recovery resets the attempt count.
  static const recoveredAfter = Duration(seconds: 30);

  /// Progress is saved this often while playing (PLAYER.md §7.6).
  static const saveEverySeconds = 10;

  /// How long an open waits for the node that serves the file before it
  /// opens the API's URL as it is ([_servedUrl]).
  static const nodeLookupLimit = Duration(seconds: 5);

  /// How long Skip intro stays up by itself in each range.
  static const introPinnedFor = Duration(seconds: 8);

  /// Up to this far a jump lands exactly where it was asked; further, on the
  /// keyframe nearest to it, which shows much sooner on Android (the owner,
  /// 2026-12-28).
  static const exactSeekUpTo = Duration(seconds: 60);

  /// The longest intro a video opens past ([_startPastIntro]). A longer range
  /// waits for the file's length, which says whether anything follows it.
  static const _introToOpenPast = Duration(minutes: 5);

  /// A file opened from here on has [_landing] until it gets there.
  static const _landingFrom = Duration(seconds: 10);

  /// See [_landing].
  static const _landingFloor = Duration(seconds: 2);

  /// Players open now: background checks wait for them.
  static int openCount = 0;

  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _watchdog;

  @override
  PlayerState build() {
    engine = ref.read(playerEngineFactoryProvider)();
    _library = ref.read(libraryRepositoryProvider);
    _subscriptions.addAll([
      engine.position.listen(_onPosition),
      engine.buffered.listen((b) => buffered.value = b),
      engine.duration.listen(_onDuration),
      engine.aspectRatio.listen((r) {
        if (r != state.aspectRatio) state = state.copyWith(aspectRatio: r);
      }),
      engine.playing.listen(_onPlaying),
      engine.buffering.listen(_onBuffering),
      engine.completed.listen(_onCompleted),
      engine.errors.listen(_onError),
      engine.subtitleErrors.listen((_) => _onSubtitleError()),
      engine.subtitleText.listen(_onSubtitleText),
    ]);
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    final saved = ref
        .read(preferenceStoreProvider)
        .value
        ?.getInt(PreferenceKeys.playerVolume);
    final volume = (saved ?? 100).clamp(0, 100).toDouble();
    unawaited(engine.setVolume(volume));
    // The size setting also sizes styled (libass) subtitles; the Flutter
    // layer reads it itself.
    unawaited(
      engine.setSubtitleScale(ref.read(settingsProvider).subtitleSize.scale),
    );
    ref.listen(
      settingsProvider.select((s) => s.subtitleSize),
      (_, size) => unawaited(engine.setSubtitleScale(size.scale)),
    );
    ref.onDispose(_dispose);
    openCount++;
    ref.onDispose(() => openCount--);
    // The flight recorder: every change, with where playback was.
    logEvent(
      'player',
      'open ${request.videoId}'
          '${request.start == null ? '' : ' at ${formatClock(request.start!)}'}'
          ' (${engine.runtimeType})',
    );
    CrashReports.note(ReportNote.player, what: ReportWord.open);
    MemoryLog.playerOpened();
    listenSelf((before, after) {
      final change = describePlayerChange(before, after);
      if (change != null) _log(change);
      if (before == null) return;
      if (after.phase != before.phase) {
        CrashReports.note(ReportNote.phase, what: after.phase);
      }
      if (after.quality case final q? when q != before.quality) {
        CrashReports.note(ReportNote.quality, number: q.height);
      }
    });
    ref
      ..listen(reachProvider.select((r) => r.returns), (_, _) {
        if (state.phase != PlayerPhase.failed || !_lostConnection) {
          if (_local || state.episodesSavedOnly) unawaited(_fillIn(_session));
          return;
        }
        _log('Cinemana is back, going on');
        unawaited(retry());
      })
      ..listen(
        reachProvider.select((r) => r.isAway),
        (_, _) => unawaited(_findSaved()),
      );
    Future.microtask(() {
      unawaited(_findSaved());
      unawaited(
        _load(request.videoId, episode: request.episode, start: request.start),
      );
    });
    return PlayerState.initial(request).copyWith(volume: volume);
  }

  void _dispose() {
    _log('close');
    CrashReports.note(ReportNote.player, what: ReportWord.close);
    _session++;
    _watchdog?.cancel();
    _countdown?.cancel();
    _introTimer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    unawaited(engine.dispose());
    MemoryLog.playerClosed();
    position.dispose();
    buffered.dispose();
    subtitleLines.dispose();
  }

  // ---------------------------------------------------------------------------
  // Engine events

  void _onPosition(Duration p) {
    if (_switching) return;
    if (_landing) {
      if (p < _landingFloor) return;
      _landing = false;
    }
    position.value = p;
    if (state.phase == PlayerPhase.loading && p > _resumeAt) {
      state = state.copyWith(phase: PlayerPhase.ready);
    }
    if (state.phase == PlayerPhase.ready) {
      _resumeAt = p;
      _updateUpNext();
      _updateIntro();
      final recoveredAt = _recoveredAt;
      if (recoveredAt != null && p - recoveredAt >= recoveredAfter) {
        _attempt = 0;
        _recoveredAt = null;
      }
    }
  }

  void _onDuration(Duration d) {
    if (d != state.duration) state = state.copyWith(duration: d);
  }

  void _onPlaying(bool playing) {
    if (playing != state.playing) state = state.copyWith(playing: playing);
    if (!_switching) _updateUpNext();
  }

  void _onBuffering(bool buffering) {
    if (buffering != state.buffering) {
      state = state.copyWith(buffering: buffering);
    }
    // Opened and buffered, though maybe paused. (A failed open stays
    // buffering, PLAYER.md §13.)
    if (!buffering &&
        !_switching &&
        state.phase == PlayerPhase.loading &&
        state.quality != null &&
        engine.currentDuration > Duration.zero) {
      state = state.copyWith(phase: PlayerPhase.ready);
    }
  }

  void _onCompleted(bool completed) {
    if (!completed) return;
    if (state.phase == PlayerPhase.failed || _recovering) return;
    final duration = engine.currentDuration;
    final at = position.value;
    if (duration > Duration.zero && at >= duration - endTolerance) {
      state = state.copyWith(phase: PlayerPhase.ended, playing: false);
      saveProgress();
      _updateUpNext();
    } else {
      unawaited(_recover('ended early'));
    }
  }

  void _onError(String error) {
    // mpv's errors name the URL, signature included: never log a query.
    _log('engine error: ${ApiClient.scrubForLog(error)}');
    CrashReports.note(ReportNote.engine, what: ReportWord.error);
    if (state.phase != PlayerPhase.failed &&
        engine.isDecoderError(error) &&
        _lowerQuality()) {
      return;
    }
    // On mpv, mid-play errors are often blips it gets over by itself; the
    // watchdog and the early-completion check catch the real failures.
    // ExoPlayer stops on every error, paused too, so it's reopened at once.
    final phase = state.phase;
    if ((phase == PlayerPhase.loading && state.quality != null) ||
        (phase == PlayerPhase.ready && engine.errorsStopPlayback)) {
      unawaited(_recover('engine error'));
    }
  }

  // ---------------------------------------------------------------------------
  // Intents

  Future<void> togglePlay() => state.playing ? pause() : play();

  Future<void> play() async {
    _log('play');
    noteActivity();
    _userPaused = false;
    if (state.upNext == UpNext.stillWatching) {
      state = state.copyWith(upNext: UpNext.none);
    }
    if (state.phase == PlayerPhase.ended) {
      state = state.copyWith(phase: PlayerPhase.ready);
      await _seekToStart();
    }
    await engine.play();
  }

  Future<void> pause() async {
    _log('pause');
    noteActivity();
    _userPaused = true;
    await engine.pause();
    saveProgress();
  }

  /// The user's own jump. [exact] for one of any length that has to land on
  /// [to].
  Future<void> seek(Duration to, {bool exact = false}) {
    noteActivity();
    if (to < position.value) _keepIntroAt(to);
    return _seekTo(to, exact: exact);
  }

  /// From the beginning, as if just opened: its intro skips by itself again.
  Future<void> _seekToStart() {
    noteActivity();
    _introsKept.clear();
    return _seekTo(Duration.zero);
  }

  @override
  Future<void> _seekTo(Duration to, {bool exact = false}) async {
    _log('seek to ${formatClock(to)}');
    // Straight to its end: one jump, one wait.
    if (_introToSkip(to) case final intro?) {
      _introsKept.add(intro);
      _log('past the intro, to ${formatClock(intro.end)}');
      return _seekTo(intro.end, exact: true);
    }
    final duration = state.duration;
    final clamped = to < Duration.zero
        ? Duration.zero
        : (duration > Duration.zero && to > duration ? duration : to);
    final near = (clamped - position.value).abs() <= exactSeekUpTo;
    position.value = clamped;
    _resumeAt = clamped;
    _landing = false;
    _stallTicks = 0;
    if (state.phase == PlayerPhase.ended && clamped < duration) {
      state = state.copyWith(phase: PlayerPhase.ready);
    }
    // The very end stays the end.
    await engine.seek(clamped, exact: exact || near || clamped == duration);
    saveProgress();
    _updateUpNext();
    _updateIntro();
  }

  /// From the beginning, after an automatic resume.
  Future<void> startOver() async {
    state = state.copyWith(clearResumedFrom: true);
    await _seekToStart();
  }

  /// Hides "Resuming from …".
  void dismissResumed() => state = state.copyWith(clearResumedFrom: true);

  /// Saves how far the current video was watched. Called on a timer, on
  /// pause, seek, episode change, the end, leaving the player and the app
  /// going to the background.
  @override
  void saveProgress() {
    final duration = state.duration;
    // Nothing is known before the file opened (a resume shows its start).
    if (duration <= Duration.zero) return;
    if (state.phase == PlayerPhase.loading ||
        state.phase == PlayerPhase.failed) {
      return;
    }
    final at = state.phase == PlayerPhase.ended ? duration : position.value;
    if (_alreadyWatched && at < WatchProgress.resumeAfter) return;
    _alreadyWatched = false;
    final item = request.item;
    final episode = state.episode;
    unawaited(
      _library
          .save(
            WatchProgress(
              videoId: state.videoId,
              seriesId: request.isSeries ? item.seriesId : null,
              season: episode?.season,
              episode: episode?.episode,
              position: at,
              duration: duration,
              updatedAt: DateTime.now(),
              title: item.title,
              posterUrl: item.posterUrl,
              kind: request.isSeries ? VideoKind.series : VideoKind.movies,
            ),
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> seekBy(Duration delta) => seek(position.value + delta);

  /// Sets the volume (0–100), unmutes, and remembers it for next time.
  Future<void> setVolume(double volume) async {
    noteActivity();
    final v = volume.clamp(0, 100).toDouble();
    state = state.copyWith(volume: v, muted: false);
    await engine.setVolume(v);
    await ref
        .read(preferenceStoreProvider)
        .value
        ?.setInt(PreferenceKeys.playerVolume, v.round());
  }

  /// ↑ / ↓ and the scroll wheel. From mute, it starts again at 0.
  Future<void> changeVolume(double delta) =>
      setVolume((state.muted ? 0 : state.volume) + delta);

  /// M: mute, or back to the volume before.
  Future<void> toggleMute() async {
    noteActivity();
    final muted = !state.muted;
    state = state.copyWith(muted: muted);
    await engine.setVolume(muted ? 0 : state.volume);
  }

  /// 0–9: jump to that tenth of the video.
  Future<void> seekToTenth(int tenth) =>
      seek(state.duration * (tenth.clamp(0, 9) / 10));

  Future<void> setSpeed(double speed) async {
    _log('speed $speed');
    noteActivity();
    state = state.copyWith(speed: speed);
    await engine.setRate(speed);
  }

  void setFit(VideoFit fit) => state = state.copyWith(fit: fit);

  /// Fit → Fill → Stretch → Fit (the fit chip). Returns the new fit.
  VideoFit cycleFit() {
    const order = VideoFit.values;
    final next = order[(order.indexOf(state.fit) + 1) % order.length];
    setFit(next);
    return next;
  }

  /// Switches quality at the current position, keeping play/pause, speed and
  /// the subtitle. The choice holds for the next episodes too.
  @override
  Future<void> selectQuality(VideoSource source) async {
    _log('quality ${source.label}');
    noteActivity();
    if (source.url == state.quality?.url) return;
    _chosenHeight = source.height;
    final at = position.value;
    _resumeAt = at;
    _switching = true;
    state = state.copyWith(quality: source, phase: PlayerPhase.loading);
    await _openCurrent(_session, start: at);
  }

  /// After a failure: load again from where playback stopped.
  Future<void> retry() =>
      _load(state.videoId, episode: state.episode, start: _resumeAt);

  /// Switches to [episode], keeping quality, subtitle choice and speed. It
  /// resumes where that episode was left, if it was.
  @override
  Future<void> playEpisode(Episode episode) {
    _log('episode ${episode.id} (S${episode.season}E${episode.episode})');
    noteActivity();
    _userPaused = false;
    saveProgress();
    return _load(episode.id, episode: episode);
  }
}
