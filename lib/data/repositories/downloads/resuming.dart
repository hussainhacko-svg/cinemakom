part of '../downloads_repository.dart';

/// Pause, Resume, Retry and Download again (docs/DOWNLOADS.md §5.5, §5.8).
mixin _Resuming on _DownloadsCore {
  /// Resumes on their way, by video ID (see [_oneAtATime]).
  final _resumes = <String, Future<void>>{};

  @override
  Future<void> pause(String videoId) => _serial(() async {
    final d = await _store.get(videoId);
    if (d == null ||
        (d.status != DownloadStatus.running &&
            d.status != DownloadStatus.queued)) {
      return;
    }
    _clearTimers(videoId);
    final done = _currentBytes(d);
    _pendingUserPause.add(videoId);
    try {
      final paused = await _downloader.pause(videoId);
      if (!paused) {
        // Not running in the engine: in the holding queue, or between
        // retries, which the engine can't pause. Stop it, keeping what it
        // saved, and mark it paused: Resume continues from those bytes, or
        // enqueues it when there are none (docs/DOWNLOADS.md §5.2, §2
        // decision 15).
        await _stopTask(videoId);
      }
      _appPausedAt[videoId] = _elapsed();
      _lastProgressSavedAt.remove(videoId);
      _log(
        '$videoId ${d.status.name} -> paused (user${paused ? '' : ', engine stop'}) '
        'bytes=$done/${d.totalBytes ?? "?"}',
      );
      await _store.put(
        d.copyWith(
          status: DownloadStatus.paused,
          pausedByUser: true,
          downloadedBytes: done,
          updatedAt: _clock(),
        ),
      );
      _setProgress(videoId, null);
    } finally {
      _pendingUserPause.remove(videoId);
    }
  });

  /// Resumes a paused download, or tries a failed one again, with a fresh
  /// URL: from the partial file when there is one, else from the start.
  ///
  /// When the stored quality is no longer available and [switchTo] is `null`,
  /// returns [ResumeQualityGone] without altering the download so the UI can
  /// ask the user first (docs/DOWNLOADS.md §5.5). Pass [switchTo] once the
  /// user confirms switching quality.
  @override
  Future<ResumeOutcome> resume(String videoId, {VideoSource? switchTo}) =>
      _oneAtATime(
        videoId,
        () => _resumeNow(videoId, switchTo: switchTo, when: _stopped),
      );

  /// Runs [work] once any resume of [videoId] on its way has ended, so two
  /// never start the same download: the second sees what the first did.
  Future<T> _oneAtATime<T>(String videoId, Future<T> Function() work) {
    final result = (_resumes[videoId] ?? Future<void>.value()).then(
      (_) => work(),
    );
    final tail = result.then<void>((_) {}, onError: (_) {});
    _resumes[videoId] = tail;
    unawaited(
      tail.then((_) {
        if (identical(_resumes[videoId], tail)) _resumes.remove(videoId);
      }),
    );
    return result;
  }

  /// An automatic resume of [videoId], if [when] still holds once its fresh
  /// link is in. Called from inside the queue, so never awaited there: the
  /// resume waits its turn in the queue.
  @override
  void _resumeLater(
    String videoId, {
    required bool Function(Download) when,
    bool forceRestart = false,
  }) {
    if (_disposed) return;
    unawaited(
      _oneAtATime(
        videoId,
        () => _resumeNow(
          videoId,
          when: when,
          automatic: true,
          forceRestart: forceRestart,
        ),
      ).catchError((Object e) {
        _log('$videoId automatic resume error: $e');
        return const ResumeFailed();
      }),
    );
  }

  /// Fetches what resuming [videoId] needs (a fresh link, or [switchTo]'s
  /// size) outside the queue, so a slow network never holds up other
  /// downloads' events and controls, then applies it in the queue if the
  /// row still is what [when] asks for (the user may have paused or deleted
  /// it meanwhile).
  Future<ResumeOutcome> _resumeNow(
    String videoId, {
    required bool Function(Download) when,
    bool forceRestart = false,
    bool automatic = false,
    VideoSource? switchTo,
  }) async {
    final first = await _store.get(videoId);
    if (first == null || first.status == DownloadStatus.complete) {
      return const ResumeFailed();
    }
    // Downloaded, its file being checked: nothing to resume, whoever asks.
    if (first.status == DownloadStatus.checking) return _alreadyGoing(first);
    if (!when(first)) return _alreadyGoing(first);
    // A damaged file was deleted: its Download again starts from 0, with
    // the file as the server has it now (decision 11).
    if (first.problem == DownloadProblem.damaged) forceRestart = true;

    // The user's Resume while Cinemana can't be reached: it waits at once,
    // not after a request that can't be answered, then looks all the same
    if (!automatic && switchTo == null && !forceRestart && _cinemanaAway) {
      final waits = await _serial(() async {
        final d = await _store.get(videoId);
        return d != null &&
            when(d) &&
            await _waitForConnection(d, "Cinemana can't be reached");
      });
      if (waits) {
        _resumeLater(videoId, when: (d) => d.isWaitingForConnection);
        return const ResumeFailed(DownloadProblem.network);
      }
    }

    List<VideoSource>? sources;
    int? size;
    int? realSize;
    StreamProbe? probe;
    var changed = false;
    if (switchTo != null) {
      probe = await _api.probeStream(switchTo.url);
      size = _sizeFrom(probe) ?? await sizeOf(switchTo);
    } else {
      try {
        sources = await _media.streams(videoId, fresh: true);
      } on Object {
        sources = null;
      }
      final exact = sources?.where((s) => s.label == first.quality).firstOrNull;
      if (exact != null) {
        // The node that serves it now, and whether it's still the same file
        // (§13 rules 13 and 14). A restart takes whatever is there now.
        probe = await _api.probeStream(
          exact.url,
          ifMatch: forceRestart ? null : first.etag,
        );
        if (probe is ProbeChanged) {
          changed = true;
          probe = await _api.probeStream(exact.url);
        }
      }
      // A file at its place but no size on record: finished while the app
      // wasn't listening, or a copy cut short. The real size tells.
      if (exact != null &&
          (first.totalBytes ?? 0) <= 0 &&
          File(await _downloader.pathOf(_spot(first))).existsSync()) {
        final bytes = _sizeFrom(probe) ?? await sizeOf(exact);
        realSize = bytes != null && bytes > 0 ? bytes : null;
      }
    }
    if (_disposed) return const ResumeFailed();

    return _serial(() async {
      final d = await _store.get(videoId);
      if (d == null || d.status == DownloadStatus.complete) {
        return const ResumeFailed();
      }
      if (d.status == DownloadStatus.checking) return _alreadyGoing(d);
      if (!when(d)) return _alreadyGoing(d);
      if (!automatic) _clearRetryCounters(videoId);
      return _applyResume(
        d,
        sources: sources,
        switchTo: switchTo,
        switchSize: size,
        realSize: realSize,
        forceRestart: forceRestart || changed,
        changed: changed,
        automatic: automatic,
        probe: probe,
      );
    });
  }

  /// An automatic continue of [d] whose fresh link couldn't be had though
  /// the device is online: in the background with no download running,
  /// Android gives the app no network (`Failed host lookup`), while a run
  /// of the engine's has it (docs/DOWNLOADS.md §13.28). So the engine
  /// continues with the link it has: its run refreshes it first
  /// (`refreshSignedUrl`, on the same node) and asks for the same file
  /// (`If-Match`). `false` when there's nothing to continue from: the row
  /// fails as before.
  Future<bool> _resumeInEngine(Download d) async {
    if (d.downloadedBytes <= 0) return false;
    final queued = d.copyWith(
      status: DownloadStatus.queued,
      pausedByUser: false,
      clearProblem: true,
      updatedAt: _clock(),
    );
    if (!await _downloader.resume(
      d.videoId,
      null,
      notice: _taskNotice(queued, _displayName(queued)),
    )) {
      return false;
    }
    _reconnectAttempts.remove(d.videoId);
    await _store.put(queued);
    _appPausedAt.remove(d.videoId);
    _log(
      '${d.videoId} ${d.status.name} -> queued (resume, no link from here: '
      'the engine refreshes it) '
      'bytes=${queued.downloadedBytes}/${queued.totalBytes ?? "?"}',
    );
    return true;
  }

  /// The queue's part of a resume, with what [_resumeNow] fetched:
  /// [sources] is `null` when the fresh link couldn't be had, and
  /// [realSize] the file's size when the row had none.
  Future<ResumeOutcome> _applyResume(
    Download row, {
    required List<VideoSource>? sources,
    required bool forceRestart,
    required bool automatic,
    bool changed = false,
    VideoSource? switchTo,
    int? switchSize,
    int? realSize,
    StreamProbe? probe,
  }) async {
    var d = row;
    final videoId = d.videoId;
    _clearTimers(videoId);

    if (switchTo != null) {
      // The user confirmed another quality: start over in it (rule 1).
      return _restartIn(d, switchTo, bytes: switchSize, probe: probe);
    }

    if (sources == null) {
      _suspectCinemana();
      if (automatic && d.isWaitingForConnection) {
        // The network is back but the API isn't reachable yet.
        _retryReconnect(videoId);
        return const ResumeFailed(DownloadProblem.network);
      }
      if (automatic && _online && !_cinemanaAway && await _resumeInEngine(d)) {
        return const ResumeStarted(startedOver: false);
      }
      await _fail(d, DownloadProblem.network);
      return const ResumeFailed(DownloadProblem.network);
    }
    final exact = sources.where((s) => s.label == d.quality).firstOrNull;
    if (exact == null) {
      final fallback = pickQuality(sources, _height(d.quality));
      if (fallback == null || automatic) {
        // Never switch quality silently on an automatic retry.
        await _fail(d, DownloadProblem.unavailable);
        return const ResumeFailed(DownloadProblem.unavailable);
      }
      _log(
        '$videoId quality ${d.quality} gone -> asking user (fallback=${fallback.label})',
      );
      return ResumeQualityGone(
        previousQuality: d.quality,
        fallback: fallback,
        available: sources,
      );
    }
    if (_probeProblem(probe) case final problem?) {
      _log('${d.videoId} ${d.status.name} -> not served${_nodeNote(probe)}');
      await _fail(d, problem);
      return ResumeFailed(problem);
    }
    if (changed) {
      _log('$videoId the file changed on the server (412) -> starting over');
    }
    final url = _urlFrom(probe, exact.url);
    if ((d.totalBytes ?? 0) <= 0 && realSize != null) {
      final file = File(await _downloader.pathOf(_spot(d)));
      if (file.existsSync() && file.lengthSync() == realSize) {
        _log('$videoId file already whole ($realSize bytes) -> complete');
        await _complete(d.copyWith(totalBytes: realSize));
        return const ResumeStarted(startedOver: false);
      }
      d = d.copyWith(totalBytes: realSize);
    }
    _reconnectAttempts.remove(videoId);

    final queued = d.copyWith(
      status: DownloadStatus.queued,
      pausedByUser: false,
      clearProblem: true,
      updatedAt: _clock(),
    );
    await _store.put(queued);
    _appPausedAt.remove(videoId);

    if (!forceRestart &&
        await _downloader.resume(
          videoId,
          url,
          notice: _taskNotice(queued, _displayName(queued)),
        )) {
      _log(
        '$videoId ${d.status.name} -> queued (resume) '
        'bytes=${queued.downloadedBytes}/${queued.totalBytes ?? "?"}'
        '${_nodeNote(probe)}',
      );
      return const ResumeStarted(startedOver: false);
    }

    // Rule 1: no resume data (or forced restart) -> remove the old task and
    // its temp file first, then enqueue from 0.
    await _cancelTask(videoId);
    final hadProgress = d.downloadedBytes > 0;
    final restarted = queued.copyWith(
      downloadedBytes: 0,
      startedOver: hadProgress || forceRestart,
      updatedAt: _clock(),
      // A new start takes the file as it is now (§13 rules 12 and 13).
      etag: _etagFrom(probe),
      clearEtag: _etagFrom(probe) == null,
      md5Checksum: _md5From(probe),
      clearMd5Checksum: _md5From(probe) == null,
      totalBytes: _sizeFrom(probe),
      clearChecked: true,
    );
    await _store.put(restarted);
    await _sweep(exclude: {videoId});
    _log(
      '$videoId ${d.status.name} -> queued (restart, startedOver=${restarted.startedOver})',
    );
    if (!await _downloader.enqueue(_job(restarted, url))) {
      await _fail(restarted, DownloadProblem.unknown);
      return const ResumeFailed(DownloadProblem.unknown);
    }
    return ResumeStarted(startedOver: restarted.startedOver);
  }

  /// Starts [d] over from 0 in [source]'s quality: a new file name for the
  /// quality (its subtitles renamed to match, so players still pair them),
  /// the new size, and the old task and temp file gone (rule 1).
  Future<ResumeOutcome> _restartIn(
    Download d,
    VideoSource source, {
    required int? bytes,
    bool startedOver = true,
    StreamProbe? probe,
  }) async {
    final videoId = d.videoId;
    if (_probeProblem(probe) case final problem?) {
      _log('$videoId ${source.label} not served${_nodeNote(probe)}');
      return ResumeFailed(problem);
    }
    await _cancelTask(videoId);
    var moved = d;
    if (source.label != d.quality) {
      final oldStem = p.basenameWithoutExtension(d.fileName);
      final ext = p.extension(d.fileName);
      // "Title 1080p (2)" -> "Title 720p", then made unique again.
      final bare = oldStem.replaceFirst(RegExp(r' \(\d+\)$'), '');
      final at = bare.lastIndexOf(d.quality);
      final newBase = at < 0
          ? '$bare ${source.label}'
          : bare.replaceRange(at, at + d.quality.length, source.label);
      final dir = p.dirname(await _downloader.pathOf(_spot(d)));
      final stem = d.baseDirectory == 'root'
          ? uniqueFileStem(
              dir,
              newBase,
              ext: ext,
              taken: await _takenPaths(videoId),
            )
          : newBase;
      final subtitles = <DownloadedSubtitle>[];
      for (final s in d.subtitles) {
        final name = s.fileName.startsWith(oldStem)
            ? '$stem${s.fileName.substring(oldStem.length)}'
            : s.fileName;
        try {
          if (name != s.fileName) {
            await File(p.join(dir, s.fileName)).rename(p.join(dir, name));
          }
          subtitles.add(
            DownloadedSubtitle(
              language: s.language,
              fileName: name,
              format: s.format,
            ),
          );
        } on FileSystemException {
          // Gone: without this one.
        }
      }
      moved = d.copyWith(
        quality: source.label,
        fileName: '$stem$ext',
        subtitles: subtitles,
      );
    }
    final next = moved.copyWith(
      status: DownloadStatus.queued,
      downloadedBytes: 0,
      totalBytes: bytes,
      clearTotalBytes: bytes == null,
      pausedByUser: false,
      startedOver: startedOver && d.downloadedBytes > 0,
      clearProblem: true,
      updatedAt: _clock(),
      etag: _etagFrom(probe),
      clearEtag: _etagFrom(probe) == null,
      md5Checksum: _md5From(probe),
      clearMd5Checksum: _md5From(probe) == null,
      clearChecked: true,
    );
    await _store.put(next);
    _appPausedAt.remove(videoId);
    await _sweep(exclude: {videoId});
    _log(
      '$videoId quality ${d.quality} -> ${source.label} (restart) '
      'bytes=0/${bytes ?? "?"}${_nodeNote(probe)}',
    );
    if (!await _downloader.enqueue(_job(next, _urlFrom(probe, source.url)))) {
      await _fail(next, DownloadProblem.unknown);
      return const ResumeFailed(DownloadProblem.unknown);
    }
    return ResumeStarted(startedOver: next.startedOver);
  }

  /// Downloads again a finished download whose file was removed outside the
  /// app, in the same quality and place, with its subtitles saved again
  /// (docs/DOWNLOADS.md §5.8). The row stays as it is until the download
  /// can start: when its quality is gone it returns [ResumeQualityGone] so
  /// the UI can ask, then pass the user's pick as [switchTo].
  Future<ResumeOutcome> redownload(String videoId, {VideoSource? switchTo}) =>
      _oneAtATime(videoId, () async {
        final first = await _store.get(videoId);
        if (first == null) return const ResumeFailed();
        if (first.status != DownloadStatus.complete) {
          return _resumeNow(videoId, switchTo: switchTo, when: _stopped);
        }
        // The link, the size and the subtitles, outside the queue.
        final VideoSource source;
        if (switchTo != null) {
          source = switchTo;
        } else {
          final List<VideoSource> sources;
          try {
            sources = await _media.streams(videoId, fresh: true);
          } on Object {
            return const ResumeFailed(DownloadProblem.network);
          }
          final exact = sources
              .where((s) => s.label == first.quality)
              .firstOrNull;
          if (exact == null) {
            final fallback = pickQuality(sources, _height(first.quality));
            if (fallback == null) {
              return const ResumeFailed(DownloadProblem.unavailable);
            }
            return ResumeQualityGone(
              previousQuality: first.quality,
              fallback: fallback,
              available: sources,
            );
          }
          source = exact;
        }
        final probe = await _api.probeStream(source.url);
        final bytes = _sizeFrom(probe) ?? await sizeOf(source);
        // Subtitles removed with the video come back now, not after it.
        final dir = p.dirname(await _downloader.pathOf(_spot(first)));
        final lost = first.subtitles.any(
          (s) => !File(p.join(dir, s.fileName)).existsSync(),
        );
        final saved = lost || first.subtitles.isEmpty
            ? await _saveSubtitles(
                videoId,
                _spot(first),
                p.basenameWithoutExtension(first.fileName),
              )
            : const <DownloadedSubtitle>[];
        if (_disposed) return const ResumeFailed();

        return _serial(() async {
          final d = await _store.get(videoId);
          if (d == null || !_sameFile(d, first)) {
            // Deleted meanwhile: what was saved for it goes too.
            await _dropSubtitles(first, saved);
            return const ResumeFailed();
          }
          if (d.status != DownloadStatus.complete) return _alreadyGoing(d);
          _forget(videoId);
          _clearMissing(videoId);
          final row = saved.isNotEmpty ? d.copyWith(subtitles: saved) : d;
          _log('$videoId complete (file removed) -> downloading again');
          return _restartIn(
            row,
            source,
            bytes: bytes,
            startedOver: false,
            probe: probe,
          );
        });
      });
}

/// What the user can resume or retry.
bool _stopped(Download d) =>
    d.status == DownloadStatus.paused || d.status == DownloadStatus.failed;

/// A resume that found nothing to do: started already, or stopped again.
ResumeOutcome _alreadyGoing(Download d) =>
    d.status == DownloadStatus.queued ||
        d.status == DownloadStatus.running ||
        d.status == DownloadStatus.checking
    ? const ResumeStarted(startedOver: false)
    : const ResumeFailed();

int _height(String quality) =>
    int.tryParse(RegExp(r'\d{3,4}').firstMatch(quality)?[0] ?? '') ?? 1080;
