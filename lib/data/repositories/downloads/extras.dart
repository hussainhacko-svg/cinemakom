part of '../downloads_repository.dart';

/// What comes with a video: its subtitles and its poster.
mixin _Extras on _DownloadsCore {
  var _savingPosters = false;

  var _morePosters = false;

  /// Posters the server refused: not asked for again until the next start.
  final _noPoster = <String>{};

  /// Saves the posters of the downloads that have none yet, one at a time
  /// (docs/OFFLINE.md §4.8): after a download starts, and for those from
  /// before, when Cinemana can be reached.
  @override
  Future<void> savePosters() async {
    final posters = _posters;
    if (posters == null || _disposed) return;
    if (_savingPosters) {
      _morePosters = true;
      return;
    }
    _savingPosters = true;
    try {
      do {
        _morePosters = false;
        final urls = {
          for (final d in await _store.all())
            if (d.posterUrl case final url? when !_noPoster.contains(url)) url,
        };
        for (final url in urls) {
          if (_disposed) return;
          if (await posters.find(url) != null) continue;
          try {
            await posters.save(url, _api.downloadFile);
          } on ApiException catch (e) {
            // Tried again when Cinemana is back, or at the next download
            if (e.isConnection) return;
            _noPoster.add(url);
          }
        }
      } while (_morePosters);
    } on Object catch (e) {
      _log('posters not saved: ${e.runtimeType}');
    } finally {
      _savingPosters = false;
    }
  }

  @override
  Future<void> _restoreMissingSubtitles(Download d, String videoPath) async {
    final dir = p.dirname(videoPath);
    final stem = p.basenameWithoutExtension(d.fileName);
    try {
      final tracks = oneTrackPerLanguage(await _media.subtitles(d.videoId));
      for (final s in d.subtitles) {
        final target = p.join(dir, s.fileName);
        if (File(target).existsSync()) continue;
        final track = tracks
            .where(
              (t) => t.languageCode == s.language && t.format.name == s.format,
            )
            .firstOrNull;
        if (track == null) continue;
        try {
          await _api.downloadFile(track.url, target);
          _log('${d.videoId} restored missing subtitle $stem (${s.language})');
        } on Object {
          // Offline or unavailable; try again next reconcile.
        }
      }
    } on Object {
      // Offline; skip silently.
    }
  }

  /// Saves [d]'s subtitles outside the queue, then lists them in its row if
  /// the row still has that file. If it's gone (deleted meanwhile), the
  /// files go too.
  @override
  Future<void> _addSubtitles(Download d) async {
    final saved = await _saveSubtitles(
      d.videoId,
      _spot(d),
      p.basenameWithoutExtension(d.fileName),
    );
    if (saved.isEmpty || _disposed) return;
    await _serial(() async {
      final now = await _store.get(d.videoId);
      if (now == null || !_sameFile(now, d)) {
        await _dropSubtitles(d, saved);
        return;
      }
      final listed = {for (final s in now.subtitles) s.fileName};
      await _store.put(
        now.copyWith(
          subtitles: [
            ...now.subtitles,
            for (final s in saved)
              if (!listed.contains(s.fileName)) s,
          ],
        ),
      );
    });
  }

  /// Saves the plain Arabic and English subtitles (and the styled Arabic
  /// one when [styledSubtitles]) beside the video. Failures are skipped:
  /// a download never waits on its subtitles.
  @override
  Future<List<DownloadedSubtitle>> _saveSubtitles(
    String videoId,
    FileSpot spot,
    String stem,
  ) async {
    final List<SubtitleTrack> tracks;
    try {
      tracks = oneTrackPerLanguage(await _media.subtitles(videoId));
    } on Object {
      return const [];
    }
    final wanted = [
      for (final t in tracks)
        if ((t.languageCode == 'ar' || t.languageCode == 'en') &&
            (!t.isStyled || styledSubtitles))
          t,
    ];
    if (wanted.isEmpty) return const [];
    final String dir;
    try {
      dir = p.dirname(await _downloader.pathOf(spot));
      await Directory(dir).create(recursive: true);
    } on Object {
      return const [];
    }
    final saved = <DownloadedSubtitle>[];
    for (final t in wanted) {
      final name =
          '$stem.${t.languageCode}${t.isStyled ? '.styled' : ''}'
          '.${t.format.name}';
      try {
        await _api.downloadFile(t.url, p.join(dir, name));
        saved.add(
          DownloadedSubtitle(
            language: t.languageCode,
            fileName: name,
            format: t.format.name,
          ),
        );
      } on Object {
        // Without this one.
      }
    }
    return saved;
  }

  /// Deletes [saved] subtitles of [d], whose row is gone or moved, and their
  /// folder if that leaves it empty (they may have made it again).
  @override
  Future<void> _dropSubtitles(
    Download d,
    List<DownloadedSubtitle> saved,
  ) async {
    if (saved.isEmpty) return;
    final dir = p.dirname(await _downloader.pathOf(_spot(d)));
    for (final s in saved) {
      try {
        await File(p.join(dir, s.fileName)).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
    try {
      final folder = Directory(dir);
      if (await folder.list().isEmpty) await folder.delete();
    } on FileSystemException {
      // Not empty, or gone.
    }
  }
}

/// Whether [a] and [b] are the same file.
bool _sameFile(Download a, Download b) =>
    a.baseDirectory == b.baseDirectory &&
    a.directory == b.directory &&
    a.fileName == b.fileName;
