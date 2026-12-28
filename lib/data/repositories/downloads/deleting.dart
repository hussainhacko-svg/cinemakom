part of '../downloads_repository.dart';

/// Deleting downloads and their files.
mixin _Deleting on _DownloadsCore {
  var _filesDeletedCount = 0;

  /// Stops a download that isn't finished and removes it.
  Future<bool> cancel(String videoId) => delete(videoId);

  /// Removes a download, finished or not: its video, its partial file, its
  /// subtitles and its row.
  ///
  /// False when another program has the video open, which keeps Windows from
  /// deleting it: the download then stays as it was. Before, its row went
  /// and the file stayed on the disk for good, since the cleanup never
  /// touches a video no row claims (docs/DOWNLOADS.md §13.52).
  ///
  /// False too when Android refuses to delete a video from before a
  /// reinstall (§5.6b). With [leaveFile] the download then goes from the
  /// list anyway: the user was told that the video stays.
  Future<bool> delete(String videoId, {bool leaveFile = false}) =>
      _serial(() => _delete(videoId, leaveFile: leaveFile));

  @override
  Future<bool> _delete(String videoId, {bool leaveFile = false}) async {
    final d = await _store.get(videoId);
    if (d == null) return true;
    final video = await _downloader.pathOf(_spot(d));
    // One the engine still works on has no video yet
    final mayHaveVideo = switch (d.status) {
      DownloadStatus.complete ||
      DownloadStatus.checking ||
      DownloadStatus.failed => true,
      _ => false,
    };
    if (mayHaveVideo) {
      await _stopCheck(videoId); // our own hold on it
      final deleted = await _deleteVideo(video);
      if (!deleted && leaveFile) {
        _log('$videoId leaves the list, its video stays on the device');
      } else if (!deleted) {
        _log('$videoId not deleted: its video is in use, or refused');
        if (d.status == DownloadStatus.checking) await _complete(d);
        return false;
      }
    }
    _forget(videoId);
    _clearMissing(videoId);
    if (d.status.isActive) {
      await _cancelTask(videoId);
    } else {
      // Its "Downloaded" or "Damaged" goes with it (decision 17)
      await _downloader.clearVerdict(videoId);
      // and the engine's record of it: left, the next start took it for a
      // new download of this video (§13.23, fault 5)
      await _downloader.forgetRecord(videoId);
    }
    _setProgress(videoId, null);
    await _store.remove(videoId);
    _log('${d.videoId} ${d.status.name} -> deleted');
    final dir = p.dirname(video);
    for (final path in [
      video,
      for (final s in d.subtitles) p.join(dir, s.fileName),
    ]) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Already gone, or from before a reinstall.
        if (File(path).existsSync()) await _noMedia.delete(path);
      }
    }
    try {
      final folder = Directory(dir);
      // Its range files too: canceled in ranges, the engine removes them
      // after this, and the folder they left would stay (T-11, §13.22)
      final name = p.basename(video);
      await for (final e in folder.list(followLinks: false)) {
        if (e is File && isChunkFileOf(p.basename(e.path), name)) {
          try {
            await e.delete();
          } on FileSystemException {
            // Gone already.
          }
        }
      }
      if (await folder.list().isEmpty) await folder.delete();
    } on FileSystemException {
      // Not empty, or gone.
    }
    await _sweep();
    if (!_disposed) _filesDeleted.add(++_filesDeletedCount);
    return true;
  }

  /// Deletes the file at [path]. False only when another program has it
  /// open (Windows' sharing and lock violations) and still does after 2 s:
  /// a virus scanner or a thumbnail lets go sooner, a player doesn't. Or
  /// when Android refuses, and the user hasn't allowed the folder (§5.6b).
  Future<bool> _deleteVideo(String path) async {
    for (var tries = 1; ; tries++) {
      try {
        await File(path).delete();
        return true;
      } on FileSystemException catch (e) {
        final busy =
            Platform.isWindows && const {32, 33}.contains(e.osError?.errorCode);
        if (!busy) {
          if (!File(path).existsSync()) return true; // Already gone.
          return await _noMedia.delete(path) ?? true;
        }
        if (tries == 8) return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// Removes every downloaded episode of [titleId] (or the movie). Returns
  /// how many stayed, their videos open in another program ([delete]).
  Future<int> deleteTitle(String titleId) => _serial(
    () async => _deleteAll([
      for (final d in await _store.all())
        if (d.titleId == titleId) d.videoId,
    ]),
  );

  /// Removes these downloads and their files (a season's episodes). Returns
  /// how many stayed, as [deleteTitle].
  /// [leaveFiles] as [delete]'s leaveFile.
  Future<int> deleteEach(Iterable<String> videoIds, {bool leaveFiles = false}) {
    final ids = videoIds.toList();
    return _serial(() => _deleteAll(ids, leaveFiles: leaveFiles));
  }

  Future<int> _deleteAll(
    List<String> videoIds, {
    bool leaveFiles = false,
  }) async {
    var stayed = 0;
    for (final id in videoIds) {
      if (!await _delete(id, leaveFile: leaveFiles)) stayed++;
    }
    return stayed;
  }
}
