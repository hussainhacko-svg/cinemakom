part of '../downloads_repository.dart';

/// Every row checked against the engine and the disk (docs/DOWNLOADS.md §5.4,
/// §5.7), and the guard of one the engine went quiet on (rule 4).
mixin _Reconciling on _DownloadsCore {
  @override
  void _armStallGuard(String id) {
    if (_disposed) return;
    _stallTimers.remove(id)?.cancel();
    _stallTimers[id] = Timer(stallGuardDuration, () {
      _stallTimers.remove(id);
      if (!_disposed) unawaited(_serial(() => _onStallGuard(id)));
    });
  }

  Future<void> _onStallGuard(String id) async {
    final d = await _store.get(id);
    if (d == null || d.status != DownloadStatus.running) return;
    final ending = (_progress[id]?.fraction ?? 0) >= _endFraction;
    // Status updates the engine couldn't hand over (it keeps them natively):
    // they arrive as events, after this check.
    if (ending) await _downloader.sync();
    final info = (await _downloader.known())[id];
    final state = info?.state;
    final done = _currentBytes(d);
    switch (state) {
      case DownloaderState.running || DownloaderState.queued:
        _log('$id stall-guard check: engine still ${state!.name}');
        // Moving a big file can take a while: keep asking until it ends.
        if (ending) _armStallGuard(id);
      case DownloaderState.paused:
        // Nothing ran again: paused outside the app (the notification's
        // Pause). It keeps its resume data, so it's the user's pause.
        _setProgress(id, null);
        _log(
          '$id running -> paused (outside the app, engine paused) '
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
      case DownloaderState.complete:
        await _complete(d.copyWith(downloadedBytes: done));
      case DownloaderState.failed:
        _setProgress(id, null);
        await _failFromStatus(
          d.copyWith(downloadedBytes: done),
          info?.failure ?? DownloaderStatus(id, DownloaderState.failed),
        );
      case DownloaderState.canceled || null:
        _setProgress(id, null);
        _log(
          '$id running -> failed reason=interrupted (stall guard, '
          'engine=${state?.name ?? "none"}) bytes=$done/${d.totalBytes ?? "?"}',
        );
        await _fail(
          d.copyWith(downloadedBytes: done),
          DownloadProblem.interrupted,
        );
    }
  }

  /// Runs [DownloadsJanitor] to remove stray temp files, half-written videos,
  /// orphan subtitles and empty folders (docs/DOWNLOADS.md §5.7).
  ///
  /// [exclude]: rows whose engine task was just cancelled for a restart, so
  /// their old temp file doesn't keep a slot.
  @override
  Future<JanitorReport> _sweep({Set<String> exclude = const {}}) async {
    try {
      final rows = await _store.all();
      final tempDirs = await _downloader.tempDirs();
      final root = await _root();
      // The root as an absolute folder (the fallback names it by base
      // directory).
      final rootDir = root.baseDirectory == 'root'
          ? root.directory
          : p.dirname(
              await _downloader.pathOf(
                FileSpot(root.baseDirectory, root.directory, 'x'),
              ),
            );
      try {
        await _posters?.keepOnly([for (final d in rows) ?d.posterUrl]);
      } on Object catch (e) {
        _log('posters not swept: ${e.runtimeType}');
      }
      final legacy = _legacyRoot;
      final protectedTemp = await _downloader.protectedTempFiles({
        for (final d in rows)
          if (d.status.isActive) d.videoId,
      });
      return await _janitor.sweep(
        rows: rows,
        tempDirs: tempDirs,
        downloadRoots: {rootDir},
        privateRoots: [?legacy],
        pathOf: (d) => _downloader.pathOf(_spot(d)),
        canResume: _downloader.canResume,
        exclude: exclude,
        protectedTemp: protectedTemp,
        tempFilesPerDownload: _downloader.tempFilesPerDownload,
      );
    } on Object catch (e) {
      _log('janitor error: $e');
      return const JanitorReport();
    }
  }

  /// Bytes currently occupied by engine temp files (for the storage line).
  Future<int> tempBytes() async {
    try {
      return await _janitor.tempBytes(await _downloader.tempDirs());
    } on Object {
      return 0;
    }
  }

  /// Re-checks every row against the engine (docs/DOWNLOADS.md §5.4). Called
  /// on `AppLifecycleState.resumed` and when Downloads opens; throttled to at
  /// most once every [reconcileCooldown] unless [force] is true.
  Future<void> reconcile({bool force = false}) async {
    if (!_started || _disposed) return;
    final now = _clock();
    if (!force &&
        _lastReconcileAt != null &&
        now.difference(_lastReconcileAt!) < reconcileCooldown) {
      return;
    }
    _lastReconcileAt = now;
    try {
      await _downloader.sync();
      await _serial(_reconcile);
      if (quietOnReturn case final limit?) {
        await _serial(() => _checkQuiet(limit));
      }
      // In front with the network up and nothing found standing still: what
      // was cut off behind went on by itself
      if (_online && _inFront()) _cutBehind = false;
    } on Object catch (e) {
      _log('reconcile error: $e');
    }
  }

  Future<void> _reconcile({bool initial = false}) async {
    final known = await _downloader.known();
    final now = _clock();
    final inGrace =
        _startedAt != null &&
        rescheduleGrace > Duration.zero &&
        now.difference(_startedAt!) < rescheduleGrace;
    var hasPendingUnknown = false;
    final missingNow = <String>{};

    for (final d in await _store.all()) {
      if (!d.status.isActive) {
        final path = await _downloader.pathOf(_spot(d));
        if (!File(path).existsSync()) {
          missingNow.add(d.videoId);
        } else if (d.subtitles.isNotEmpty) {
          // Re-fetch any subtitle removed outside the app in the background (§5.8).
          final dir = p.dirname(path);
          final subMissing = d.subtitles.any(
            (s) => !File(p.join(dir, s.fileName)).existsSync(),
          );
          if (subMissing) {
            unawaited(_restoreMissingSubtitles(d, path));
          }
        }
        continue;
      }
      // Downloaded, and the app stopped while checking it: check it again
      // (the engine may have forgotten the task by now; the file is there).
      if (d.status == DownloadStatus.checking) {
        await _complete(d);
        continue;
      }
      final info = known[d.videoId];
      final state = info?.state;

      // Pick up any higher byte count reported by the engine record.
      var row = d;
      if (info != null) {
        final total = info.expectedBytes ?? d.totalBytes;
        final done = (info.fraction != null && total != null && total > 0)
            ? (total * info.fraction!).round().clamp(0, total)
            : d.downloadedBytes;
        if (done > d.downloadedBytes ||
            (d.totalBytes == null && total != null)) {
          row = d.copyWith(downloadedBytes: done, totalBytes: total);
        }
      }

      if (state == DownloaderState.complete) {
        // Checked already, and its file deleted: only Download again helps.
        // Before, every return to the app checked the missing file and said
        // "damaged" again
        if (row.status == DownloadStatus.failed &&
            row.problem == DownloadProblem.damaged) {
          continue;
        }
        await _complete(row);
        continue;
      }

      // Safety net if a task finished while backgrounded and its status event
      // wasn't delivered before reconcile: the destination file only appears
      // once the download completes. Only a file of exactly the expected size
      // counts: one of unknown size may be a half-written copy (§3.4).
      if (state != DownloaderState.running && row.totalBytes != null) {
        try {
          final videoFile = File(await _downloader.pathOf(_spot(row)));
          if (videoFile.existsSync() &&
              videoFile.lengthSync() == row.totalBytes) {
            await _complete(row);
            continue;
          }
        } on FileSystemException {
          // Gone while checking: not finished.
        }
      }

      // The engine's own state wins, except moments after the app paused it
      // (rule 2): a task resumed from the notification, or rescheduled after
      // a reconcile marked it interrupted, is downloading again.
      final engineActive =
          state == DownloaderState.running || state == DownloaderState.queued;
      if (engineActive && _pauseNotTaken(row)) {
        // Paused by the user, but the engine hasn't taken it (§13.26: a
        // download in ranges whose run the system had stopped pauses only
        // when it runs again). Before, this turned the row back to queued:
        // Pause was refused. Ask again; the row stays paused.
        _log('${row.videoId} reconcile: the pause not taken yet, asking again');
        unawaited(_downloader.pause(row.videoId));
        continue;
      }
      // Only its record says so (the system killed the run, §13.48): nothing
      // downloads, and this row goes on when it's resumed
      if (engineActive &&
          !info!.live &&
          (row.status == DownloadStatus.failed ||
              row.status == DownloadStatus.paused)) {
        continue;
      }
      if (engineActive &&
          (row.status == DownloadStatus.failed ||
              row.status == DownloadStatus.paused) &&
          !_stopping(row.videoId)) {
        final next = state == DownloaderState.running
            ? DownloadStatus.running
            : DownloadStatus.queued;
        _clearTimers(row.videoId);
        _log('${row.videoId} reconcile ${row.status.name} -> ${next.name}');
        await _store.put(
          row.copyWith(
            status: next,
            pausedByUser: false,
            clearProblem: true,
            updatedAt: now,
          ),
        );
        continue;
      }
      if (row.status == DownloadStatus.failed) continue;

      if (state == null || state == DownloaderState.canceled) {
        // User-paused holding-queue tasks and connectivity-paused tasks are
        // allowed to have no active engine task.
        if (row.status == DownloadStatus.paused) continue;
        if (inGrace) {
          hasPendingUnknown = true;
          continue;
        }
        final resumable = await _downloader.canResume(row.videoId);
        _setProgress(row.videoId, null);
        _clearTimers(row.videoId);
        _log(
          '${row.videoId} reconcile ${row.status.name} -> failed '
          'reason=interrupted (unknown to engine, resumable=$resumable) '
          'bytes=${row.downloadedBytes}/${row.totalBytes ?? "?"}',
        );
        await _store.put(
          row.copyWith(
            status: DownloadStatus.failed,
            problem: DownloadProblem.interrupted,
            startedOver: !resumable && row.downloadedBytes > 0,
            updatedAt: now,
          ),
        );
      } else if (state == DownloaderState.failed) {
        _setProgress(row.videoId, null);
        _clearTimers(row.videoId);
        final failure =
            info?.failure ??
            DownloaderStatus(row.videoId, DownloaderState.failed);
        await _failFromStatus(row, failure);
      } else if (state == DownloaderState.paused) {
        if (row.status == DownloadStatus.paused) {
          if (row != d) await _store.put(row.copyWith(updatedAt: now));
        } else {
          // Paused in the engine, not by the app (rule 4): the notification's
          // Pause once nothing ran again for a while, else keep running and
          // let the guard check again.
          final stale =
              row.updatedAt != null &&
              now.difference(row.updatedAt!) >= stallGuardDuration;
          if (stale) {
            _setProgress(row.videoId, null);
            _clearTimers(row.videoId);
            _log(
              '${row.videoId} reconcile ${row.status.name} -> paused '
              '(outside the app) '
              'bytes=${row.downloadedBytes}/${row.totalBytes ?? "?"}',
            );
            await _store.put(
              row.copyWith(
                status: DownloadStatus.paused,
                pausedByUser: true,
                updatedAt: now,
              ),
            );
          } else {
            if (row != d) await _store.put(row.copyWith(updatedAt: now));
            _armStallGuard(row.videoId);
          }
        }
      } else if (state == DownloaderState.running) {
        // (A paused row the app is still stopping stays paused.)
        if (row.status == DownloadStatus.queued) {
          _clearTimers(row.videoId);
          _log('${row.videoId} reconcile ${row.status.name} -> running');
          await _store.put(
            row.copyWith(
              status: DownloadStatus.running,
              pausedByUser: false,
              clearProblem: true,
              updatedAt: now,
            ),
          );
        }
      }
    }

    _setMissing(missingNow);

    if (hasPendingUnknown && _rescheduleTimer == null && !_disposed) {
      final remaining = _startedAt == null
          ? rescheduleGrace
          : rescheduleGrace - now.difference(_startedAt!);
      final delay = remaining.isNegative ? Duration.zero : remaining;
      _rescheduleTimer = Timer(delay, () {
        _rescheduleTimer = null;
        if (!_disposed) unawaited(_serial(_reconcile));
      });
    } else if (!hasPendingUnknown) {
      await _sweep();
      await _continueFailed(initial ? 'app started' : 're-check');
    }
  }
}

/// A download this far along is finishing: the engine is moving the file
/// into place and its last events are due.
const _endFraction = 0.99;
