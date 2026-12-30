part of '../downloads_repository.dart';

/// Waiting for a connection or for Cinemana, and going on when they're back
/// (docs/DOWNLOADS.md §5.5, docs/OFFLINE.md §4.8).
mixin _Waiting on _DownloadsCore {
  Reach _reachSeen = const Reach(ReachState.unknown);

  void _sayWaitedBehind() {
    _cutBehind = false;
    _log('a download cut off behind waited for the app to be opened');
    _waitedBehind.add(null);
  }

  /// Pauses running downloads when the network drops (keeping their resume
  /// data indefinitely, "Waiting for connection") and resumes them with
  /// fresh URLs when it returns (docs/DOWNLOADS.md §5.5).
  ///
  /// Queued downloads are left to the engine: one in the holding queue has
  /// nothing to lose, and one waiting to retry can't be paused, and
  /// cancelling it would throw its resume data away. The engine retries it
  /// (10 times, 2 s to 512 s apart).
  Future<void> _onConnectivity(bool online) async {
    if (_disposed) return;
    if (online != _online) _log('network ${online ? 'back' : 'gone'}');
    _online = online;
    final rows = await _store.all();
    final unfinished = rows.any(
      (d) =>
          d.status == DownloadStatus.running ||
          d.status == DownloadStatus.queued ||
          d.isWaitingForConnection ||
          (d.status == DownloadStatus.failed &&
              d.problem == DownloadProblem.network),
    );
    if (!online && !_inFront()) _cutBehind = _cutBehind || unfinished;
    if (online && _cutBehind && _inFront()) {
      final frontAt = _frontAt;
      if (unfinished &&
          frontAt != null &&
          _elapsed() - frontAt < _heardOnReturn) {
        _sayWaitedBehind();
      }
      _cutBehind = false;
    }
    if (!online) {
      for (final d in rows) {
        if (d.status != DownloadStatus.running) continue;
        await _pauseToWait(d, 'offline');
      }
      // Android stops a download's job when the network goes (its
      // constraint), often before the app hears the network is gone: that
      // arrived as a network failure. It waits for the connection too
      // (docs/DOWNLOADS.md §13.21).
      await _waitInsteadOfFailed(rows);
    } else {
      await _continueAll('network back');
    }
  }

  /// What failed for lack of a connection moments ago waits for it.
  Future<void> _waitInsteadOfFailed(List<Download> rows) async {
    for (final d in rows) {
      if (d.status != DownloadStatus.failed ||
          d.problem != DownloadProblem.network ||
          _clock().difference(d.updatedAt ?? DateTime(0)) > _justFailed) {
        continue;
      }
      await _waitForConnection(d, 'failed (network) just before');
    }
  }

  /// Resumes what waits for a connection and what failed for a reason that
  /// may pass.
  Future<void> _continueAll(String why) async {
    if (_disposed) return;
    for (final d in await _store.all()) {
      if (!d.isWaitingForConnection) continue;
      _reconnectAttempts.remove(d.videoId);
      _awayTries.remove(d.videoId);
      _log('${d.videoId} $why -> auto-resuming');
      _resumeLater(d.videoId, when: (d) => d.isWaitingForConnection);
    }
    await _continueFailed(why);
  }

  /// Cinemana went or is back, or the device changed networks (docs/OFFLINE.md
  /// §4.8). A running download is never touched: the engine and [_checkQuiet]
  /// see to it.
  void _onReach(Reach reach) {
    final before = _reachSeen;
    _reachSeen = reach;
    if (_disposed) return;
    if (reach.isAway && !before.isAway) {
      unawaited(
        _serial(() async {
          if (_cinemanaAway) await _waitInsteadOfFailed(await _store.all());
        }),
      );
    } else if (reach.returns != before.returns) {
      unawaited(_serial(() => _continueAll('Cinemana is back')));
    } else if (reach.network != before.network && !reach.isAway) {
      // Once it's known whether Cinemana answers on this one
      unawaited(
        _reach!.checkNow().then((_) async {
          if (_disposed || _reach.value.isAway) return;
          await _serial(() => _continueAll('another network'));
        }),
      );
    }
    if (reach.state == ReachState.reachable &&
        before.state != ReachState.reachable) {
      unawaited(savePosters());
    }
  }

  /// Pauses running [d] as "Waiting for connection", keeping its bytes;
  /// false when the engine had nothing running to pause. [stop]: the engine
  /// holds it between two tries, where it can't be paused, only stopped.
  Future<bool> _pauseToWait(Download d, String why, {bool stop = false}) async {
    final done = _currentBytes(d);
    _pendingNetworkPause.add(d.videoId);
    try {
      if (stop) {
        await _stopTask(d.videoId);
      } else if (!await _downloader.pause(d.videoId)) {
        // Not running in the engine any more (finishing, failing or
        // between retries): its own events say what happened.
        _log('${d.videoId} $why: engine could not pause, left as is');
        return false;
      }
      // Its ranges' last progress can still arrive: no resume from outside
      // the app (§13.37: it dropped the app's own resume, and the download
      // stayed Paused)
      _appPausedAt[d.videoId] = _elapsed();
      _clearTimers(d.videoId);
      _setProgress(d.videoId, null);
      _bytesSeen.remove(d.videoId);
      _log(
        '${d.videoId} ${d.status.name} -> paused (waiting for connection'
        '${why == 'offline' ? '' : ', $why'}) '
        'bytes=$done/${d.totalBytes ?? "?"}',
      );
      await _store.put(
        d.copyWith(
          status: DownloadStatus.paused,
          pausedByUser: false,
          downloadedBytes: done,
          updatedAt: _clock(),
        ),
      );
      return true;
    } finally {
      _pendingNetworkPause.remove(d.videoId);
    }
  }

  /// [quietLimit]'s and [quietOnReturn]'s check: a running download whose
  /// bytes haven't grown for [limit], with the network up, is paused and
  /// resumed from its bytes, which runs every range again. Not in its last
  /// percent (the join). One the engine holds between two tries (up to
  /// 512 s) counts too, one waiting its turn doesn't.
  @override
  Future<void> _checkQuiet(Duration limit) async {
    if (_disposed || !_online) return;
    final now = _elapsed();
    final rows = await _store.all();
    final waits = {
      if (rows.any((d) => d.status == DownloadStatus.queued))
        for (final MapEntry(:key, :value)
            in (await _downloader.known()).entries)
          if (value.waitsToRetry) key,
    };
    final running = {
      for (final d in rows)
        if (d.status == DownloadStatus.running ||
            (d.status == DownloadStatus.queued && waits.contains(d.videoId)))
          d.videoId: d,
    };
    _bytesSeen.removeWhere((id, _) => !running.containsKey(id));
    // Waiting with the network up: the CDN or the API didn't answer its
    // resume and the tries ran out (the CDN down, not the network). Before
    // the watch, the engine failed it after ~25 min and the slow retries
    // went on; now it tries again every [slowRetryDelays]' first wait, so it
    // still continues by itself when they're back.
    for (final MapEntry(key: id, value: at) in [..._gaveUpAt.entries]) {
      if (now - at < slowRetryDelays.first) continue;
      _gaveUpAt.remove(id);
      final d = await _store.get(id);
      if (d == null || !d.isWaitingForConnection) continue;
      _reconnectAttempts.remove(id);
      _log('$id waiting with the network up -> resuming');
      _resumeLater(id, when: (d) => d.isWaitingForConnection);
    }
    for (final d in running.values) {
      final seen = _bytesSeen[d.videoId];
      if (seen == null) {
        _bytesSeen[d.videoId] = (_currentBytes(d), now);
        continue;
      }
      if (now - seen.$2 < limit) continue;
      if ((_progress[d.videoId]?.fraction ?? 0) >= _endFraction) continue;
      final stop = d.status == DownloadStatus.queued;
      // Nothing to continue from: the engine's own try stands
      if (stop && !await _downloader.canResume(d.videoId)) continue;
      _bytesSeen.remove(d.videoId);
      _suspectCinemana();
      final why = 'no bytes for ${(now - seen.$2).inSeconds} s';
      if (await _pauseToWait(d, why, stop: stop)) {
        _log('${d.videoId} $why -> resuming');
        if (_cutBehind) _sayWaitedBehind();
        _resumeLater(d.videoId, when: (d) => d.isWaitingForConnection);
      }
    }
  }

  /// Continues every download that failed for a passing reason, from its
  /// partial file (rule 5), at most once a minute each. One that could only
  /// start over with bytes saved is left to the user's Retry, so a lot of
  /// downloaded data is never thrown away without them seeing it.
  @override
  Future<void> _continueFailed(String why) async {
    if (_disposed || !_online) return;
    for (final d in await _store.all()) {
      if (d.status != DownloadStatus.failed ||
          !DownloadsRepository.passingProblems.contains(d.problem)) {
        continue;
      }
      if (_within(
        _autoContinuedAt,
        d.videoId,
        DownloadsRepository.autoContinueGap,
      )) {
        continue;
      }
      if (d.downloadedBytes > 0 && !await _downloader.canResume(d.videoId)) {
        continue;
      }
      _autoContinuedAt[d.videoId] = _elapsed();
      _log('${d.videoId} failed (${d.problem!.name}) -> continuing ($why)');
      _resumeLater(d.videoId, when: _failedPassing);
    }
  }

  /// Makes [d] wait for the connection ("Waiting for connection", resumed
  /// when the network is back) if it can continue from its bytes. False when
  /// it can't: it stays as it is.
  @override
  Future<bool> _waitForConnection(Download d, String why) async {
    if (d.downloadedBytes > 0 && !await _downloader.canResume(d.videoId)) {
      return false;
    }
    _clearTimers(d.videoId);
    _setProgress(d.videoId, null);
    _log(
      '${d.videoId} ${d.status.name} -> paused (waiting for connection; '
      '$why) bytes=${d.downloadedBytes}/${d.totalBytes ?? "?"}',
    );
    await _store.put(
      d.copyWith(
        status: DownloadStatus.paused,
        pausedByUser: false,
        updatedAt: _clock(),
      ),
    );
    if (_online) _tryAgainAway(d.videoId);
    return true;
  }
}

/// The network heard back this soon after the app came to the front was
/// back before: the system had frozen the app, and the downloads with it.
const _heardOnReturn = Duration(seconds: 10);

/// How recent a network failure counts as the network going (see
/// [_onConnectivity]).
const _justFailed = Duration(seconds: 30);
