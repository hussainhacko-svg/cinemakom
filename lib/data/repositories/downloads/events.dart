part of '../downloads_repository.dart';

/// What the engine reports (docs/DOWNLOADS.md §4, §13.2).
mixin _Events on _DownloadsCore {
  /// Whether the engine runs [d] again although the row says it stopped:
  /// resumed from the notification, or rescheduled (rule 2). Not moments
  /// after the app paused it, when its last events still arrive, and, for a
  /// progress event, only when it's past the saved bytes (a late one from
  /// before the stop never is).
  bool _runsAgain(Download d, {int? done}) {
    if (d.status != DownloadStatus.paused &&
        d.status != DownloadStatus.failed) {
      return false;
    }
    if (_stopping(d.videoId)) return false;
    // The user's pause hasn't reached the engine yet (§13.26): what it runs
    // now is the run the pause is waiting for, not a resume
    if (_pauseNotTaken(d)) return false;
    // Waiting for connection: any sign of life counts.
    if (d.isWaitingForConnection) return true;
    return done == null || done > d.downloadedBytes;
  }

  Future<void> _onEvent(DownloaderEvent event) async {
    final d = await _store.get(event.taskId);
    if (d == null) return;
    // The engine is done with a file being checked or finished: a late event
    // (a second `complete`, progress, the `canceled` of a task the app
    // cleared) has nothing to change. The check's own answer decides
    // ([_afterCheck]); a finished file stays finished (§13.26: a late
    // `complete` at a start checked a verified 15 GB film again).
    if (d.status == DownloadStatus.checking ||
        d.status == DownloadStatus.complete) {
      return;
    }
    switch (event) {
      case DownloaderProgress():
        // Each run that isn't a resume (the engine's own retries) reports
        // 0% before a byte arrives: no measure of what's saved, since the
        // partial file is still there. Its `running` status says it runs.
        if (event.fraction <= 0 && d.downloadedBytes > 0) return;
        final total = event.expectedBytes ?? d.totalBytes;
        final done = total != null && total > 0
            ? (total * event.fraction).round().clamp(0, total)
            : d.downloadedBytes;
        // Rule 2 & §5.2: progress arriving means running, except when
        // complete, or stopped and not running again.
        if (d.status == DownloadStatus.complete) return;
        final stopped =
            d.status == DownloadStatus.failed ||
            d.status == DownloadStatus.paused;
        if (stopped && !_runsAgain(d, done: done)) return;
        _stallTimers.remove(d.videoId)?.cancel();
        final seen = _bytesSeen[d.videoId];
        if (seen == null || done > seen.$1) {
          _bytesSeen[d.videoId] = (done, _elapsed());
        }
        // The last percent: if the engine goes quiet now, its `complete` may
        // be stuck on the native side (seen on the TCL: 99% until the
        // Downloads tab's reconcile fetched it). The guard asks for it.
        if (event.fraction >= _endFraction) _armStallGuard(d.videoId);
        // Every byte is in: what's left is the engine's finish (a rename,
        // or the join of an older download) and then the check. The last
        // speed and time left would stand on the row until `checking`.
        final allIn = event.fraction >= 1;
        _setProgress(
          d.videoId,
          DownloadProgress(
            fraction: event.fraction,
            expectedBytes: total,
            bytesPerSecond: allIn ? null : event.bytesPerSecond,
            timeLeft: allIn ? null : event.timeLeft,
          ),
        );
        final now = _clock();
        final lastSave = _lastProgressSavedAt[d.videoId];
        final shouldPersist =
            d.status != DownloadStatus.running ||
            d.startedOver ||
            (d.totalBytes == null && event.expectedBytes != null) ||
            (done != d.downloadedBytes &&
                (lastSave == null ||
                    now.difference(lastSave) >= progressSaveInterval));
        if (shouldPersist) {
          _lastProgressSavedAt[d.videoId] = now;
          // Data flows again: the next failure starts the slow retries over.
          _slowRetries.remove(d.videoId);
          _awayTries.remove(d.videoId);
          if (d.status != DownloadStatus.running) {
            _log(
              '${d.videoId} ${d.status.name} -> running (progress'
              '${stopped ? ', resumed outside the app' : ''}) '
              'bytes=$done/${total ?? "?"}',
            );
          }
          await _store.put(
            d.copyWith(
              status: DownloadStatus.running,
              totalBytes: total,
              downloadedBytes: done,
              pausedByUser: false,
              startedOver: false,
              clearProblem: true,
              updatedAt: now,
            ),
          );
        }
      case DownloaderStatus(:final state):
        switch (state) {
          case DownloaderState.queued:
            if (d.status == DownloadStatus.queued ||
                d.status == DownloadStatus.running ||
                _runsAgain(d)) {
              final done = _currentBytes(d);
              if (d.status != DownloadStatus.queued ||
                  done != d.downloadedBytes) {
                _log(
                  '${d.videoId} ${d.status.name} -> queued '
                  'bytes=$done/${d.totalBytes ?? "?"}',
                );
                await _store.put(
                  d.copyWith(
                    status: DownloadStatus.queued,
                    downloadedBytes: done,
                    pausedByUser: false,
                    clearProblem: true,
                    updatedAt: _clock(),
                  ),
                );
              }
            }
          case DownloaderState.running:
            if (d.status == DownloadStatus.queued ||
                d.status == DownloadStatus.running ||
                _runsAgain(d)) {
              _stallTimers.remove(d.videoId)?.cancel();
              if (d.status != DownloadStatus.running) {
                // A new run gets its own time to bring bytes: the quiet check
                // paused one Android had started 3 s before (§13.37)
                _bytesSeen[d.videoId] = (_currentBytes(d), _elapsed());
                _log(
                  '${d.videoId} ${d.status.name} -> running '
                  'bytes=${d.downloadedBytes}/${d.totalBytes ?? "?"}',
                );
                await _store.put(
                  d.copyWith(
                    status: DownloadStatus.running,
                    pausedByUser: false,
                    clearProblem: true,
                    updatedAt: _clock(),
                  ),
                );
              }
            }
          case DownloaderState.paused:
            if (d.status == DownloadStatus.complete ||
                d.status == DownloadStatus.failed) {
              return;
            }
            final done = _currentBytes(d);
            if (_pendingUserPause.contains(d.videoId) ||
                (d.status == DownloadStatus.paused && d.pausedByUser)) {
              _clearTimers(d.videoId);
              _setProgress(d.videoId, null);
              await _store.put(
                d.copyWith(
                  status: DownloadStatus.paused,
                  pausedByUser: true,
                  downloadedBytes: done,
                  updatedAt: _clock(),
                ),
              );
            } else if (_pendingNetworkPause.contains(d.videoId) ||
                d.isWaitingForConnection) {
              _clearTimers(d.videoId);
              _setProgress(d.videoId, null);
              await _store.put(
                d.copyWith(
                  status: DownloadStatus.paused,
                  pausedByUser: false,
                  downloadedBytes: done,
                  updatedAt: _clock(),
                ),
              );
            } else {
              // Rule 4 (§5.2): a `paused` the app didn't ask for. Either the
              // engine's time limit (the next run follows within seconds) or
              // the notification's Pause: stay `running`, save the bytes, and
              // let the guard ask the engine again.
              _log(
                '${d.videoId} engine paused, not by the app -> keeping running '
                '(guard armed) bytes=$done/${d.totalBytes ?? "?"}',
              );
              await _store.put(
                d.copyWith(
                  status: DownloadStatus.running,
                  downloadedBytes: done,
                  updatedAt: _clock(),
                ),
              );
              _armStallGuard(d.videoId);
            }
          case DownloaderState.complete:
            _clearTimers(d.videoId);
            await _complete(d);
          case DownloaderState.canceled:
            _clearTimers(d.videoId);
            _setProgress(d.videoId, null);
            await _onCanceled(d);
          case DownloaderState.failed:
            _clearTimers(d.videoId);
            final done = _currentBytes(d);
            _setProgress(d.videoId, null);
            await _failed(d.copyWith(downloadedBytes: done), event);
        }
    }
  }

  /// A `canceled` the app didn't cause is the notification's Cancel: the
  /// user threw the download away, so it's removed like an in-app cancel.
  /// The engine is asked first, so a task that runs again (a new attempt
  /// under the same ID) is never removed.
  Future<void> _onCanceled(Download d) async {
    if (!d.status.isActive) return;
    if (_within(_internalCancelAt, d.videoId, internalCancelWindow)) return;
    final state = (await _downloader.known())[d.videoId]?.state;
    if (state != null && state != DownloaderState.canceled) return;
    _log('${d.videoId} canceled outside the app -> removing');
    await _delete(d.videoId);
  }
}
