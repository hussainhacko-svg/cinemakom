part of '../downloads_repository.dart';

/// A download that failed: what its row says, and the tries that follow by
/// themselves (docs/DOWNLOADS.md §5.5).
mixin _Failing on _DownloadsCore {
  /// After a passing failure, continues [id] by itself later
  /// ([slowRetryDelays], the last one repeating up to 12 tries, about 5 h).
  void _scheduleSlowRetry(String id) {
    if (_disposed || slowRetryDelays.isEmpty) return;
    final attempt = (_slowRetries[id] ?? 0) + 1;
    if (attempt > 12) {
      _log('$id no more slow retries; Retry or a restart continues it');
      return;
    }
    _slowRetries[id] = attempt;
    final delay =
        slowRetryDelays[(attempt - 1).clamp(0, slowRetryDelays.length - 1)];
    _log('$id slow retry $attempt in ${delay.inMinutes} min');
    _retryTimers.remove(id)?.cancel();
    _retryTimers[id] = Timer(delay, () {
      _retryTimers.remove(id);
      if (_disposed) return;
      unawaited(
        _serial(() async {
          final d = await _store.get(id);
          if (d == null ||
              d.status != DownloadStatus.failed ||
              !DownloadsRepository.passingProblems.contains(d.problem)) {
            return;
          }
          if (!_online) return; // The network's return continues it.
          if (d.downloadedBytes > 0 && !await _downloader.canResume(id)) {
            return;
          }
          _autoContinuedAt[id] = _elapsed();
          _log('$id failed (${d.problem!.name}) -> continuing (slow retry)');
          _resumeLater(id, when: _failedPassing);
        }),
      );
    });
  }

  /// The network is back but a fresh URL couldn't be fetched (DNS not ready,
  /// API down): stays "Waiting for connection" and asks again with backoff,
  /// rather than failing (PR #4 review, high 5).
  @override
  void _retryReconnect(String id) {
    if (_disposed) return;
    if (_cinemanaAway) return _tryAgainAway(id);
    final attempt = (_reconnectAttempts[id] ?? 0) + 1;
    if (attempt > DownloadsRepository.reconnectRetries) {
      _log(
        '$id still no fresh URL after ${DownloadsRepository.reconnectRetries} tries: waiting',
      );
      _gaveUpAt[id] = _elapsed();
      return;
    }
    _reconnectAttempts[id] = attempt;
    final delay = reconnectRetryBaseDelay * (1 << (attempt - 1));
    _log('$id fresh URL failed -> retry $attempt in ${delay.inSeconds}s');
    _retryTimers.remove(id)?.cancel();
    _retryTimers[id] = Timer(delay, () {
      _retryTimers.remove(id);
      if (_disposed) return;
      unawaited(
        _serial(() async {
          final d = await _store.get(id);
          if (d != null && d.isWaitingForConnection) {
            _resumeLater(id, when: (d) => d.isWaitingForConnection);
          }
        }),
      );
    });
  }

  /// [id] waits for Cinemana, whose return resumes it. In case that's never
  /// noticed (the app behind, or only its website down), it also tries again
  /// after [slowRetryDelays], the last one repeating.
  @override
  void _tryAgainAway(String id) {
    if (_disposed || slowRetryDelays.isEmpty) return;
    final tries = _awayTries[id] ?? 0;
    _awayTries[id] = tries + 1;
    final delay = slowRetryDelays[tries.clamp(0, slowRetryDelays.length - 1)];
    _retryTimers.remove(id)?.cancel();
    _retryTimers[id] = Timer(delay, () {
      _retryTimers.remove(id);
      if (_disposed || !_online) return;
      _resumeLater(id, when: (d) => d.isWaitingForConnection);
    });
  }

  @override
  Future<void> _failed(Download d, DownloaderStatus e) async {
    final code = e.httpCode;

    // The user paused it: no automatic retry overrides that.
    if (d.status == DownloadStatus.paused && d.pausedByUser) {
      await _failFromStatus(d, e);
      return;
    }

    // HTTP 401/403 (expired signed link): fetch fresh URL and resume once.
    if ((code == 401 || code == 403) && _autoRetried.add(d.videoId)) {
      _log('${d.videoId} HTTP $code -> auto-retrying with fresh URL');
      _resumeLater(d.videoId, when: _notPausedByUser);
      return;
    }

    // "Task timed out": shouldn't happen in foreground mode; retry once.
    if (e.timedOut && _timeoutRetried.add(d.videoId)) {
      _log('${d.videoId} timed out -> auto-retrying once');
      _resumeLater(d.videoId, when: _notPausedByUser);
      return;
    }

    // HTTP 412: the file changed on the server since the download started
    // (If-Match, §13 rule 13). Its bytes can't be continued: start over with
    // the file as it is now, once, and say so ("Started over").
    if (code == 412 && _changedRetried.add(d.videoId)) {
      _log('${d.videoId} HTTP 412 (the file changed) -> starting over');
      _resumeLater(d.videoId, forceRestart: true, when: _notPausedByUser);
      return;
    }

    // HTTP 416 or ETag/resume mismatch: delete temp file and restart from 0.
    if ((code == 416 || e.resumeError) && _restartRetried.add(d.videoId)) {
      _log(
        '${d.videoId} resume error (HTTP ${code ?? "-"}) -> restarting from 0',
      );
      _resumeLater(d.videoId, forceRestart: true, when: _notPausedByUser);
      return;
    }

    // HTTP 5xx: retry with exponential backoff up to 3 times.
    if (code != null && code >= 500 && code < 600) {
      final attempt = (_serverRetries[d.videoId] ?? 0) + 1;
      if (attempt <= 3) {
        _serverRetries[d.videoId] = attempt;
        final delay = serverRetryBaseDelay * (1 << (attempt - 1));
        _log(
          '${d.videoId} HTTP $code -> scheduling server retry $attempt/3 '
          'in ${delay.inSeconds}s',
        );
        await _store.put(
          d.copyWith(status: DownloadStatus.queued, updatedAt: _clock()),
        );
        _retryTimers.remove(d.videoId)?.cancel();
        _retryTimers[d.videoId] = Timer(delay, () {
          _retryTimers.remove(d.videoId);
          if (!_disposed) _resumeLater(d.videoId, when: _notPausedByUser);
        });
        return;
      }
    }

    await _failFromStatus(d, e);
  }

  @override
  Future<void> _failFromStatus(Download d, DownloaderStatus e) {
    final code = e.httpCode;
    final problem = e.noSpace
        ? DownloadProblem.noSpace
        : e.fileError
        ? DownloadProblem.storage
        : e.timedOut
        ? DownloadProblem.interrupted
        : (code == 401 || code == 403)
        ? DownloadProblem.linkExpired
        : (code == 404 || code == 410)
        ? DownloadProblem.unavailable
        : (code != null && code >= 500 && code < 600)
        ? DownloadProblem.server
        : (e.connectionError || code == null)
        ? DownloadProblem.network
        : DownloadProblem.unknown;
    return _fail(d, problem, detail: e.detail);
  }

  @override
  Future<void> _fail(
    Download d,
    DownloadProblem problem, {
    String? detail,
  }) async {
    // The network is gone, or it isn't Earthlink's: not a failure, a wait
    // (docs/DOWNLOADS.md §13.21, docs/OFFLINE.md §4.8)
    if (problem == DownloadProblem.network) {
      if ((!_online || _cinemanaAway) &&
          await _waitForConnection(
            d,
            _online ? "Cinemana can't be reached" : 'offline',
          )) {
        return;
      }
      // Only this one, or Cinemana? If it's away, [_onReach] hears it
      _suspectCinemana();
    }
    _clearTimers(d.videoId);
    _lastProgressSavedAt.remove(d.videoId);
    _log(
      '${d.videoId} ${d.status.name} -> failed reason=${problem.name} '
      'bytes=${d.downloadedBytes}/${d.totalBytes ?? "?"}'
      '${detail == null ? "" : " detail=$detail"}',
    );
    await _store.put(
      d.copyWith(
        status: DownloadStatus.failed,
        problem: problem,
        problemDetail: detail,
        pausedByUser: false,
        updatedAt: _clock(),
      ),
    );
    await _sweep();
    if (problem == DownloadProblem.network &&
        _online &&
        (detail?.contains('stopped by the system') ?? false)) {
      _scheduleSystemStopRetry(d.videoId);
    } else if (DownloadsRepository.passingProblems.contains(problem)) {
      _scheduleSlowRetry(d.videoId);
    }
  }

  /// Android stopped the download's job ("Task was stopped by the system"),
  /// but the network is up: nothing to wait for, so it continues from its
  /// bytes in [systemStopRetryDelay], not a slow retry's 2 min. If the stop
  /// was the network going, the app hears it within that time and the
  /// download waits for the connection instead (docs/DOWNLOADS.md §13.21).
  void _scheduleSystemStopRetry(String id) {
    if (_disposed) return;
    _log(
      '$id stopped by the system -> continuing in '
      '${systemStopRetryDelay.inSeconds} s',
    );
    _retryTimers.remove(id)?.cancel();
    _retryTimers[id] = Timer(systemStopRetryDelay, () {
      _retryTimers.remove(id);
      if (_disposed || !_online) return;
      unawaited(
        _serial(() async {
          final d = await _store.get(id);
          if (d == null || !_failedPassing(d)) return;
          if (d.downloadedBytes > 0 && !await _downloader.canResume(id)) {
            // It would start over: left to the user's Retry, as a slow
            // retry does
            _scheduleSlowRetry(id);
            return;
          }
          _autoContinuedAt[id] = _elapsed();
          _resumeLater(id, when: _failedPassing);
        }),
      );
    });
  }
}

/// A download that failed for a reason that may pass.
bool _failedPassing(Download d) =>
    d.status == DownloadStatus.failed &&
    DownloadsRepository.passingProblems.contains(d.problem);

/// Anything but the user's own pause, which no automatic retry overrides.
bool _notPausedByUser(Download d) =>
    !(d.status == DownloadStatus.paused && d.pausedByUser);
