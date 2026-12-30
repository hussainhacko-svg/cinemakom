part of '../downloads_repository.dart';

/// A finished file checked against its ETag before it's called downloaded
/// (docs/DOWNLOADS.md §13.2, rule 12).
mixin _Checking on _DownloadsCore {
  /// The engine finished [d]'s file: check it against the server's
  /// checksum before it counts as downloaded (§13.2 rule 12). The check reads
  /// the whole file (about a minute for a 4K film on a phone), so it runs on
  /// its own isolate, outside the queue: pauses and other downloads go on.
  /// [_afterCheck] applies what it found.
  @override
  Future<void> _complete(Download d) async {
    _setProgress(d.videoId, null);
    _forget(d.videoId);
    _clearMissing(d.videoId);
    if (_checks.containsKey(d.videoId)) return;
    final videoPath = await _downloader.pathOf(_spot(d));
    if (d.status != DownloadStatus.checking) {
      _log(
        '${d.videoId} ${d.status.name} -> checking '
        'bytes=${d.totalBytes ?? "?"} etag=${_etagKind(d.etag)}'
        '${d.md5Checksum == null ? "" : " md5chksum"}',
      );
    }
    final checking = d.copyWith(
      status: DownloadStatus.checking,
      downloadedBytes: d.totalBytes ?? d.downloadedBytes,
      pausedByUser: false,
      clearProblem: true,
      updatedAt: _clock(),
    );
    await _store.put(checking);
    // The part MD5s made while it downloaded (Android in ranges, patch P,
    // §13.25): only the parts not in them are read
    final known = await _downloader.knownParts(d.videoId);
    final check = _startCheck(
      videoPath,
      size: d.totalBytes,
      etag: d.etag,
      md5b64: d.md5Checksum,
      known: known,
      // "Checking · 45%" (§13.26): a long read never looks stuck
      onProgress: (f) {
        if (!_disposed && _checks[d.videoId] != null) {
          _setProgress(d.videoId, DownloadProgress(fraction: f));
        }
      },
    );
    _checks[d.videoId] = check;
    unawaited(
      check.result.then((r) async {
        if (_disposed || !identical(_checks[d.videoId], check)) return;
        await _serial(() => _afterCheck(d.videoId, check, videoPath, r));
      }),
    );
  }

  /// What [check] found about [videoId]'s file at [videoPath]: finished, or
  /// deleted and "Damaged" (decision 11: nothing downloads again by itself).
  /// A row deleted, cancelled or restarted meanwhile is left alone.
  Future<void> _afterCheck(
    String videoId,
    FileCheck check,
    String videoPath,
    FileCheckResult r,
  ) async {
    if (!identical(_checks[videoId], check)) return;
    _checks.remove(videoId);
    _setProgress(videoId, null);
    await _downloader.forgetKnownParts(videoId);
    final d = await _store.get(videoId);
    if (d == null || d.status != DownloadStatus.checking) return;
    final now = _clock();
    if (r.outcome == FileCheckOutcome.damaged) {
      _log(
        '$videoId checking -> failed reason=damaged (${r.how}, '
        '${r.took.inMilliseconds} ms) -> file deleted',
      );
      try {
        await File(videoPath).delete();
      } on FileSystemException {
        // Gone already, or held open (Windows): the janitor takes it later.
      }
      await _store.put(
        d.copyWith(
          status: DownloadStatus.failed,
          problem: DownloadProblem.damaged,
          problemDetail: r.how,
          downloadedBytes: 0,
          startedOver: false,
          updatedAt: now,
        ),
      );
      _tellVerdict(d, ok: false);
      return;
    }
    int? size;
    try {
      size = await File(videoPath).length();
    } on FileSystemException {
      size = d.totalBytes;
    }
    await _keepHidden();
    await scanMediaFile(videoPath);
    final checked = r.outcome == FileCheckOutcome.verified
        ? DownloadCheck.verified
        : DownloadCheck.unverifiable;
    // Of what was read: with part MD5s made while downloading, often
    // nothing (patch P)
    final read = r.read ?? size;
    final mbps = r.took.inMilliseconds > 0 && read != null && read > 0
        ? ' ${(read / 1e3 / r.took.inMilliseconds).toStringAsFixed(0)} MB/s'
        : '';
    final readNote = r.read == null ? '' : ', read ${r.read}';
    _log(
      '$videoId checking -> complete bytes=${size ?? "?"} '
      '${checked.name} (${r.how}$readNote, ${r.took.inMilliseconds} ms$mbps)',
    );
    final done = d.copyWith(
      status: DownloadStatus.complete,
      totalBytes: size,
      downloadedBytes: size ?? d.downloadedBytes,
      pausedByUser: false,
      startedOver: false,
      updatedAt: now,
      completedAt: now,
      clearProblem: true,
      checked: checked,
    );
    await _store.put(done);
    _tellVerdict(done, ok: true);
    await _sweep();
  }

  /// The system notification for what the check of [d]'s file found
  /// (docs/DOWNLOADS.md §2, decision 17): "Downloaded" with the size and
  /// the folder, or damaged. Only now: the engine says nothing at the end.
  void _tellVerdict(Download d, {required bool ok}) {
    final n = _notices;
    if (n == null) return;
    final name = _displayName(d);
    final body = ok
        ? _taskNotice(d, name)!.completeBody
        : n.damaged ?? n.failed;
    unawaited(
      _downloader.showVerdict(
        d.videoId,
        title: name,
        body: body,
        ok: ok,
        // A series' finished episodes are one notification; a damaged one
        // stays apart, as it needs the user
        group: ok && d.isEpisode ? (id: d.titleId, title: _titleName(d)) : null,
      ),
    );
  }

  /// Stops checking [videoId]'s file, if it is (the row is going away or
  /// starting over). Completes once the check has closed the file: Windows
  /// can't delete a file that is still open.
  @override
  Future<void> _stopCheck(String videoId) async =>
      _checks.remove(videoId)?.cancel();
}

String _etagKind(String? etag) {
  if (etag == null) return 'none';
  final e = etag.replaceAll('"', '');
  final dash = e.lastIndexOf('-');
  return dash < 0 ? 'md5' : 'parts${e.substring(dash)}';
}
