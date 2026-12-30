part of '../downloads_repository.dart';

/// Choosing what to download, and starting it.
mixin _Starting on _DownloadsCore {
  /// Every quality of [videoId], highest first, with file sizes (asked of
  /// the CDN in parallel; `null` when it doesn't say).
  Future<List<DownloadChoice>> choices(String videoId) async {
    final sources = [...await _media.streams(videoId, fresh: true)]
      ..sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));
    final sizes = await Future.wait(sources.map(sizeOf));
    return [
      for (var i = 0; i < sources.length; i++)
        DownloadChoice(sources[i], sizes[i]),
    ];
  }

  /// Downloads [item] (a movie), or its [episode], in [source]'s quality.
  /// Does nothing when it's already downloaded or on its way.
  @override
  Future<void> download(
    MediaItem item, {
    Episode? episode,
    required VideoSource source,
    int? bytes,
  }) async {
    // Android 8–9 asks for shared storage first (§5.6), and Android 13+ for
    // notifications, outside the queue: a dialog waits for the user, and
    // engine events must not.
    await _downloader.askForStorage();
    await _downloader.askToNotify();
    // Where the file is served from, and its ETag, outside the queue too.
    final probe = await _api.probeStream(source.url);
    final queued = await _serial(
      () => _download(
        item,
        episode: episode,
        source: source,
        bytes: bytes,
        probe: probe,
      ),
    );
    // Subtitles come after the video started: a download never waits on
    // them, and the queue never waits on the network.
    if (queued == null) return;
    unawaited(savePosters());
    await _addSubtitles(queued);
  }

  /// The queue's part of [download]: the row and the engine's task. Returns
  /// the queued row, or `null` when nothing was started.
  Future<Download?> _download(
    MediaItem item, {
    Episode? episode,
    required VideoSource source,
    int? bytes,
    StreamProbe? probe,
  }) async {
    final videoId = episode?.id ?? item.id;
    final existing = await _store.get(videoId);
    if (existing != null && existing.status != DownloadStatus.failed) {
      return null;
    }

    // Rule 1: a new attempt removes any old task, resume data and temp file.
    _forget(videoId);
    if (existing != null) {
      await _cancelTask(videoId);
      await _sweep(exclude: {videoId});
    } else {
      // A record a delete left (before §13.23, fault 5) isn't this one's.
      await _downloader.forgetRecord(videoId);
    }

    final root = await _root();
    if (isDesktop && root.directory != _partialRoot) {
      final partial = await platformPartialDir(root);
      if (partial != null) await _downloader.usePartialDir(partial);
      _partialRoot = root.directory;
    }
    final folder = p.join(
      root.directory,
      titleFolderName(item, fallback: item.seriesId),
    );
    final baseStem = videoFileStem(
      item,
      episode: episode,
      quality: source.label,
      fallback: videoId,
    );
    final stem = root.baseDirectory == 'root'
        ? uniqueFileStem(
            folder,
            baseStem,
            ext: '.mp4',
            taken: await _takenPaths(videoId),
          )
        : baseStem;
    final spot = FileSpot(root.baseDirectory, folder, '$stem.mp4');
    _clearMissing(videoId);

    final now = _clock();
    final download = Download(
      videoId: videoId,
      titleId: item.seriesId,
      title: item.title,
      season: episode?.season,
      episode: episode?.episode,
      episodeLast: episode == null || episode.numbering.last == episode.episode
          ? null
          : episode.numbering.last,
      finale: episode?.numbering.isFinale ?? false,
      posterUrl: item.posterUrl ?? item.hdPosterUrl,
      kind: item.kind,
      year: item.year,
      duration: episode?.duration ?? item.duration,
      quality: source.label,
      baseDirectory: spot.baseDirectory,
      directory: spot.directory,
      fileName: spot.fileName,
      totalBytes: bytes ?? _sizeFrom(probe),
      downloadedBytes: 0,
      status: DownloadStatus.queued,
      pausedByUser: false,
      startedOver: false,
      addedAt: now,
      updatedAt: now,
      etag: _etagFrom(probe),
      md5Checksum: _md5From(probe),
    );
    await _store.put(download);
    _log(
      '$videoId none -> queued quality=${source.label} '
      'bytes=0/${download.totalBytes ?? "?"}${_nodeNote(probe)}',
    );
    if (_probeProblem(probe) case final problem?) {
      await _fail(download, problem);
      return null;
    }
    if (!await _downloader.enqueue(
      _job(download, _urlFrom(probe, source.url)),
    )) {
      await _fail(download, DownloadProblem.unknown);
      return null;
    }
    return download;
  }

  /// Queues every episode in [episodes] that isn't downloaded yet, each in
  /// the quality closest to [height], with its own size (for the progress
  /// and the notification). Returns how many were queued.
  Future<int> downloadEpisodes(
    MediaItem series,
    List<Episode> episodes,
    int height,
  ) async {
    var queued = 0;
    for (final e in episodes) {
      final existing = await _store.get(e.id);
      if (existing != null && existing.status != DownloadStatus.failed) {
        continue;
      }
      final List<VideoSource> sources;
      try {
        sources = await _media.streams(e.id, fresh: true);
      } on Object {
        continue;
      }
      final source = pickQuality(sources, height);
      if (source == null) continue;
      await download(
        series,
        episode: e,
        source: source,
        bytes: await sizeOf(source),
      );
      queued++;
    }
    return queued;
  }

  /// [source]'s file size from the CDN, or `null` when it doesn't say.
  /// When the file's node answers `503` there's no size from the front, so
  /// it's asked of the other nodes, as a download would be (§13.2 rule 14;
  /// §13.23, the picker showed no size for such a quality).
  @override
  Future<int?> sizeOf(VideoSource source) async {
    try {
      final size = await _api.contentLength(source.url);
      if (size != null) return size;
      final probe = await _api.probeStream(source.url);
      return probe is ProbeServed ? probe.size : null;
    } on Object {
      return null;
    }
  }

  @override
  DownloadJob _job(Download d, String url) {
    final name = _displayName(d);
    return DownloadJob(
      taskId: d.videoId,
      url: url,
      headers: {
        ...ApiClient.defaultHeaders,
        ..._wholeFile,
        // §13 rule 13: a file that changed answers 412, never other bytes.
        'If-Match': ?d.etag,
      },
      spot: FileSpot(d.baseDirectory, d.directory, d.fileName),
      displayName: name,
      quality: d.quality,
      notice: _taskNotice(d, name),
      ranges: _ranges?.call(),
    );
  }

  /// The notification texts of [d] (§5.9). The failed text stays generic:
  /// background_downloader fixes it when the task is queued and has no
  /// placeholder for the reason; the app shows the reason.
  @override
  DownloadTaskNotice? _taskNotice(Download d, String displayName) {
    final n = _notices;
    if (n == null) return null;
    final size = d.totalBytes != null && n.formatSize != null
        ? n.formatSize!(d.totalBytes!)
        : null;
    final runningParts = [
      d.quality,
      ?size,
      '{progress}',
      '{networkSpeed}',
      '{timeRemaining}',
    ];
    final completeBody = size != null
        ? (isAndroid && n.downloadedFolder != null
              ? n.downloadedFolder!(size)
              : n.downloadedSize != null
              ? n.downloadedSize!(size)
              : n.complete)
        : n.complete;
    return DownloadTaskNotice(
      runningTitle: displayName,
      runningBody: runningParts.join(' · '),
      pausedTitle: displayName,
      pausedBody: '${n.paused} · {progress}',
      completeTitle: displayName,
      completeBody: completeBody,
      errorTitle: displayName,
      errorBody: n.failed,
    );
  }
}

/// The CDN serves ranges (206, strong ETag) but sends no `Accept-Ranges`
/// on a plain 200, so background_downloader would think a download can't
/// be paused or resumed. Asking for the whole file as a range from the
/// first byte gets a 206, and resume adds its offset to this range's
/// start (docs/API.md §3, File sizes and ranges).
const _wholeFile = {'Range': 'bytes=0-'};

String _titleName(Download d) => d.title.en ?? d.title.ar ?? '';

String _displayName(Download d) {
  final title = _titleName(d);
  return d.isEpisode
      ? '$title · S${_two(d.season!)}E${_two(d.episode!)}'
      : title;
}

String _two(int n) => n.toString().padLeft(2, '0');
