part of '../player_controller.dart';

/// Opening a video in [PlayerController]: its streams, subtitles, details
/// and episodes, from Cinemana or from the device, and the node that serves
/// its file.
mixin _Loading on _PlayerCore, _Subtitles, _UpNext, _Recovery {
  /// Bumped by every open: an open that a newer one overtook while its node
  /// was being looked for is dropped.
  int _opens = 0;

  @override
  Future<void> _load(
    String videoId, {
    Episode? episode,
    Duration? start,
  }) async {
    final session = ++_session;
    _switching = true;
    _recovering = false;
    _attempt = 0;
    _recoveredAt = null;
    _stallTicks = 0;
    _upNextHidden = false;
    _countdown?.cancel();
    _countdown = null;
    _introTimer?.cancel();
    _introsPinned.clear();
    // Trying the same video again keeps an intro the user went back to.
    if (videoId != state.videoId) _introsKept.clear();
    _resumeAt = start ?? Duration.zero;
    if (videoId != state.videoId || start == null) _alreadyWatched = false;
    position.value = _resumeAt;
    buffered.value = Duration.zero;
    _clearLines();
    final recalled = _recallSubtitles(videoId);
    state = state.copyWith(
      videoId: videoId,
      episode: episode,
      phase: PlayerPhase.loading,
      clearError: true,
      clearDetails: true,
      clearSeekPreview: true,
      clearResumedFrom: true,
      subtitleFailed: false,
      clearMissingSubtitle: true,
      subtitleDelay: _delayFor(state.subtitle),
      duration: Duration.zero,
      playing: false,
      upNext: UpNext.none,
      clearIntro: true,
      introPinned: false,
      clearAspectRatio: true,
      clearLoweredFrom: true,
    );

    final repo = _repo;
    final downloads = supportsDownloads
        ? ref.read(downloadsRepositoryProvider)
        : null;
    final saved = start == null
        ? _quietly(_library.progress(videoId), null)
        : Future<WatchProgress?>.value();
    // A downloaded file plays from disk, with its saved subtitles.
    final local = downloads == null
        ? null
        : await _quietly(downloads.playable(videoId), null);
    if (!_isCurrent(session)) return;
    _local = local != null;
    final seriesId = request.item.seriesId;
    final needsEpisodes =
        request.isSeries && (state.episodes.isEmpty || state.episodesSavedOnly);
    // A downloaded file never waits for the network (docs/OFFLINE.md O4): it
    // opens with what's on the device, and the rest joins it ([_fillIn]).
    Future<T> online<T>(Future<T> Function() load, T fallback) =>
        local == null ? _quietly(load(), fallback) : Future<T>.value(fallback);
    final streams = local == null
        ? repo.streams(videoId)
        : Future.value([
            VideoSource(
              url: local.link.toString(),
              name: local.quality,
              resolution: local.quality,
            ),
          ]);
    final details = online(() => repo.details(videoId), null);
    final tracks = local == null
        ? _quietly(repo.subtitles(videoId), const <SubtitleTrack>[])
        : Future.value(local.subtitles);
    final preview = online(() => repo.seekPreview(videoId), null);
    final episodes = !needsEpisodes
        ? Future.value(state.episodes)
        : local == null
        ? _quietly(repo.episodes(seriesId), state.episodes)
        : _quietly(downloads!.downloadedEpisodes(seriesId), state.episodes);

    final List<VideoSource> sources;
    try {
      sources = await streams;
    } on Object catch (e) {
      // Stop the other requests' results from landing later.
      if (_isCurrent(session)) _fail(e);
      return;
    }
    final (loadedDetails, loadedTracks, loadedPreview, loadedEpisodes) = (
      await details,
      await tracks,
      await preview,
      await episodes,
    );
    final progress = await saved;
    final resumeAt = progress?.resumeAt;
    await recalled;
    if (!_isCurrent(session)) return;
    if (progress != null) _alreadyWatched = progress.isFinished;
    if (resumeAt != null) {
      _resumeAt = resumeAt;
      position.value = resumeAt;
    }
    if (sources.isEmpty) {
      _fail(PlayerFailure.unavailable);
      return;
    }

    final settings = ref.read(settingsProvider);
    final quality = pickQuality(
      sources,
      _chosenHeight ?? settings.defaultQuality.height,
    )!;
    final options = subtitleOptions([
      for (final t
          in loadedTracks.isNotEmpty || local != null
              ? loadedTracks
              : loadedDetails?.subtitles ?? const <SubtitleTrack>[])
        if (engine.supportsStyledSubtitles || !t.isStyled) t,
    ]);
    final chosen = _chosenSubtitle;
    final subtitle =
        (chosen == null ? null : carryOver(options, chosen)) ??
        pickSubtitle(options, settings.defaultSubtitle);
    final missing = missingSubtitle(
      options,
      subtitle,
      picked: chosen,
      preference: settings.defaultSubtitle,
      spoken: loadedDetails == null
          ? null
          : [for (final l in loadedDetails.audioLanguages) ?l.en],
    );
    // Once for a series that never has it, and again if it comes and goes.
    if (missing == null) _missingSaid = null;

    state = state.copyWith(
      episode:
          episode ?? loadedEpisodes.where((e) => e.id == videoId).firstOrNull,
      episodes: loadedEpisodes,
      // A stream whose list failed keeps the downloaded ones it had.
      episodesSavedOnly:
          needsEpisodes &&
          (local != null || identical(loadedEpisodes, state.episodes)),
      details: loadedDetails,
      sources: sources,
      quality: quality,
      subtitles: options,
      subtitle: subtitle,
      missingSubtitle: missing == _missingSaid ? null : missing,
      subtitleDirection: _directionFor(subtitle),
      subtitleDelay: _delayFor(subtitle),
      seekPreview: loadedPreview,
      resumedFrom: resumeAt,
    );
    if (local != null) unawaited(_fillIn(session));
    // Offline, the list is only what was downloaded.
    if (request.isSeries &&
        !state.episodesSavedOnly &&
        local == null &&
        loadedEpisodes.isNotEmpty) {
      unawaited(
        _library
            .seenEpisodes(seriesId, episodeKeys(loadedEpisodes))
            .catchError((Object _) {}),
      );
    }
    _startPastIntro();
    await _openCurrent(session, start: _resumeAt);
  }

  /// What a downloaded file opened without: its details (Skip intro), its
  /// previews and the series' episodes, each as it comes. Asked again when
  /// Cinemana is back.
  Future<void> _fillIn(int session) async {
    final repo = _repo;
    final videoId = state.videoId;
    await Future.wait([
      if (_local && state.details == null)
        _quietly(repo.details(videoId), null).then((details) {
          if (details == null || !_isCurrent(session)) return;
          state = state.copyWith(details: details);
        }),
      if (_local && state.seekPreview == null)
        _quietly(repo.seekPreview(videoId), null).then((preview) {
          if (preview == null || !_isCurrent(session)) return;
          state = state.copyWith(seekPreview: preview);
        }),
      if (request.isSeries && state.episodesSavedOnly)
        _quietly(repo.episodes(request.item.seriesId), const <Episode>[]).then((
          list,
        ) {
          if (list.isEmpty || !_isCurrent(session)) return;
          state = state.copyWith(
            episode:
                state.episode ?? list.where((e) => e.id == videoId).firstOrNull,
            episodes: list,
            episodesSavedOnly: false,
          );
          _updateUpNext();
        }),
    ]);
  }

  /// The episodes that can play while Cinemana can't be reached
  /// ([PlayerState.savedIds]), and none of that once it can.
  Future<void> _findSaved() async {
    if (!request.isSeries || !supportsDownloads) return;
    if (ref.read(reachProvider).isAway) {
      final saved = await _quietly(
        ref
            .read(downloadsRepositoryProvider)
            .downloadedEpisodes(request.item.seriesId),
        const <Episode>[],
      );
      if (!ref.mounted || !ref.read(reachProvider).isAway) return;
      state = state.copyWith(savedIds: {for (final e in saved) e.id});
    } else {
      state = state.copyWith(clearSavedIds: true);
    }
    _updateUpNext();
  }

  /// Opens [PlayerState.quality] at [start] and sets the subtitle again
  /// (opening a file drops external subtitles).
  @override
  Future<void> _openCurrent(int session, {required Duration start}) async {
    final source = state.quality;
    if (source == null) return;
    final open = ++_opens;
    _stallTicks = 0;
    _landing = start >= PlayerController._landingFrom;
    final served = await _servedUrl(source);
    if (!_isCurrent(session) || open != _opens) return;
    if (served == null) {
      // Retrying can't bring back a file no node has: the next quality
      // down at once, with its own retries. The lowest is opened anyway,
      // and the usual recovery ends in the error view.
      _log('no node serves ${source.label}');
      if (_lowerQuality(why: QualityDrop.stream)) {
        _attempt = 0;
        return;
      }
    }
    await engine.open(
      EngineSource(served ?? source.url, headers: ApiClient.defaultHeaders),
      start: start,
      play: !_userPaused,
    );
    if (!_isCurrent(session)) return;
    _switching = false;
    await _applySubtitle();
  }

  /// The URL to open [source] at (docs/API.md §3, *Node failures*). The
  /// API's URL goes through the CDN's front, which can answer `503` or send
  /// the file to a node that does (cndw2, for The Gallerist's 4K and other
  /// new files, 2026-12-10), so the node that serves it is found first, as
  /// for downloads, and opened directly. `null` when every node answered
  /// `503`: the file is gone. Otherwise (a downloaded file, not the CDN,
  /// offline, an expired URL, or no answer within
  /// [PlayerController.nodeLookupLimit]) the API's URL as it is, and the
  /// usual recovery takes over if it fails.
  Future<String?> _servedUrl(VideoSource source) async {
    final api = ref.read(apiClientProvider);
    if (_local || !isOnCdn(source.url, nodes: api.nodes)) return source.url;
    final probe = await api
        .probeStream(source.url)
        .timeout(
          PlayerController.nodeLookupLimit,
          onTimeout: () => const ProbeFailed('no answer in time'),
        );
    return switch (probe) {
      ProbeServed(:final url) => url,
      ProbeGone() => null,
      _ => source.url,
    };
  }

  Future<T> _quietly<T>(Future<T> future, T fallback) async {
    try {
      return await future;
    } on Object {
      return fallback;
    }
  }

  /// Failed because Cinemana couldn't be reached: it goes on from the same
  /// second when it can (docs/OFFLINE.md §4.7).
  bool _lostConnection = false;

  @override
  void _fail(Object error) {
    _recovering = false;
    _lostConnection =
        (error is ApiException && error.isConnection) ||
        (error == PlayerFailure.playback &&
            !_local &&
            ref.read(reachProvider).isAway);
    _switching = false;
    _landing = false;
    state = state.copyWith(phase: PlayerPhase.failed, error: error);
  }
}
