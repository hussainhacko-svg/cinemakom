import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/diagnostics/event_log.dart';
import '../../core/diagnostics/start_record.dart';
import '../../core/downloads/background_file_downloader.dart';
import '../../core/downloads/connectivity_monitor.dart';
import '../../core/downloads/downloader.dart';
import '../../core/downloads/file_check.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/api_providers.dart';
import '../../core/network/cdn.dart';
import '../../core/network/reachability.dart';
import '../../core/network/reachability_providers.dart'
    show reachabilityProvider;
import '../../core/platform/platform_info.dart';
import '../../core/platform/storage_space.dart';
import '../../core/storage/preferences.dart';
import '../../core/storage/saved_posters.dart';
import '../../features/player/quality.dart';
import '../models/download.dart';
import '../models/media_item.dart';
import '../models/playback_models.dart';
import 'download_paths.dart';
import 'download_store.dart';
import 'downloads_janitor.dart';
import 'library_repository.dart';
import 'media_repository.dart';

export 'download_paths.dart'
    show DownloadRoot, defaultDesktopFolder, platformDownloadRoot;

part 'downloads/checking.dart';
part 'downloads/core.dart';
part 'downloads/deleting.dart';
part 'downloads/events.dart';
part 'downloads/extras.dart';
part 'downloads/failing.dart';
part 'downloads/gallery.dart';
part 'downloads/probe.dart';
part 'downloads/reconciling.dart';
part 'downloads/resuming.dart';
part 'downloads/starting.dart';
part 'downloads/waiting.dart';

/// What happened when the user asked to resume or retry a download
/// (docs/DOWNLOADS.md §5.5).
sealed class ResumeOutcome {
  const ResumeOutcome();
}

/// Resumed from the partial file, or started over in the same quality.
class ResumeStarted extends ResumeOutcome {
  const ResumeStarted({required this.startedOver});

  final bool startedOver;
}

/// The stored quality is gone from the server: ask the user before switching
/// to [fallback] (which starts over from 0).
class ResumeQualityGone extends ResumeOutcome {
  const ResumeQualityGone({
    required this.previousQuality,
    required this.fallback,
    required this.available,
  });

  final String previousQuality;
  final VideoSource fallback;
  final List<VideoSource> available;
}

/// Could not resume (no stream, network error, or row missing/complete).
class ResumeFailed extends ResumeOutcome {
  const ResumeFailed([this.problem]);

  final DownloadProblem? problem;
}

/// A stream a title can be downloaded in, with its size when known.
class DownloadChoice {
  const DownloadChoice(this.source, this.bytes);

  final VideoSource source;
  final int? bytes;
}

/// A downloaded file, ready to play offline.
class LocalPlayback {
  const LocalPlayback({
    required this.path,
    required this.link,
    required this.quality,
    required this.subtitles,
  });

  final String path;

  /// What the player opens: the file itself, or the document the user's
  /// folder grant opens (docs/DOWNLOADS.md §5.6b).
  final Uri link;
  final String quality;

  /// Absolute paths, with their language and format.
  final List<SubtitleTrack> subtitles;
}

/// What came of hiding or showing the download folder in the gallery
/// (docs/DOWNLOADS.md §5.6a).
enum GalleryChange {
  done,

  /// The user closed Android's folder screen without allowing the folder.
  cancelled,

  /// The user allowed another folder than the download folder.
  wrongFolder,
  failed,
}

/// Downloads (PLAN.md Phase 6, docs/DOWNLOADS.md): the video with its plain
/// Arabic and English subtitles (and the styled one where the player can draw
/// it), saved progress, state rules, pause, resume, delete, and offline
/// playback.
///
/// Signed stream URLs expire, so a download is always started, resumed or
/// retried with a fresh one (`MediaRepository.streams(fresh: true)`).
///
/// This file holds what the screens read, the start and the end. The rest is
/// in its parts, `downloads/`, one for each job.
class DownloadsRepository extends _DownloadsCore
    with
        _Gallery,
        _Extras,
        _Waiting,
        _Failing,
        _Reconciling,
        _Starting,
        _Resuming,
        _Deleting,
        _Events,
        _Checking {
  DownloadsRepository({
    required super.store,
    required super.downloader,
    required super.media,
    required super.api,
    required super.root,
    super.connectivity,
    super.janitor,
    super.fileCheck,
    super.styledSubtitles,
    super.hideFromGallery,
    super.noMedia,
    super.ranges,
    super.reach,
    super.posters,
    super.clock,
    super.elapsed,
    super.progressSaveInterval,
    super.stallGuardDuration,
    super.rescheduleGrace,
    super.reconcileCooldown,
    super.serverRetryBaseDelay,
    super.systemStopRetryDelay,
    super.userPauseGrace,
    super.quietLimit,
    super.quietOnReturn,
    super.inFront,
    super.internalCancelWindow,
    super.reconnectRetryBaseDelay,
    super.slowRetryDelays,
  });

  Timer? _quietTimer;

  /// How often [reconnectRetryBaseDelay] backs off before the row is left
  /// "Waiting for connection" for the next network change or the user.
  static const reconnectRetries = 5;

  /// The problems a download continues from by itself: on these delays,
  /// when the app comes to the front (Android also lets background work
  /// run again then), and when the network returns.
  static const passingProblems = {
    DownloadProblem.network,
    DownloadProblem.interrupted,
    DownloadProblem.server,
    DownloadProblem.linkExpired,
  };

  /// Two automatic continues of the same download are at least this apart.
  static const autoContinueGap = Duration(seconds: 60);

  StreamSubscription<DownloaderEvent>? _eventsSub;

  StreamSubscription<bool>? _connectivitySub;

  StreamSubscription<Reach>? _reachSub;

  void dispose() {
    _disposed = true;
    for (final c in _checks.values) {
      unawaited(c.cancel());
    }
    _checks.clear();
    _eventsSub?.cancel();
    _connectivitySub?.cancel();
    _reachSub?.cancel();
    _quietTimer?.cancel();
    _rescheduleTimer?.cancel();
    _rescheduleTimer = null;
    for (final t in _stallTimers.values) {
      t.cancel();
    }
    _stallTimers.clear();
    for (final t in _retryTimers.values) {
      t.cancel();
    }
    _retryTimers.clear();
    _progressChanges.close();
    _missingChanges.close();
    _filesDeleted.close();
    _waitedBehind.close();
  }

  Stream<List<Download>> watchAll() => _store.watchAll();

  /// Task IDs tapped in system notifications (opens Downloads tab, §5.9).
  Stream<String> get notificationTaps => _downloader.notificationTaps;

  /// A new number each time a deleted download's files are gone. Its row goes
  /// before the last of them (a partial file, the subtitles), and free space
  /// read then still counts those.
  Stream<int> watchFilesDeleted() => _filesDeleted.stream;

  /// An event each time a download cut off while the app was behind had to
  /// wait for the app to be opened (docs/DOWNLOADS.md §13.44).
  Stream<void> get waitedBehind => _waitedBehind.stream;

  /// The app is on screen again after being behind. Called before
  /// [reconcile].
  void cameToFront() => _frontAt = _elapsed();

  /// Video IDs of `complete` rows whose finished file was removed or moved
  /// outside the app (docs/DOWNLOADS.md §5.8).
  Stream<Set<String>> watchMissing() {
    StreamSubscription<void>? changes;
    late final StreamController<Set<String>> out;
    out = StreamController(
      onListen: () {
        out.add(Set.of(_missing));
        changes = _missingChanges.stream.listen(
          (_) => out.add(Set.of(_missing)),
        );
      },
      onCancel: () => changes?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<Download?> get(String videoId) => _store.get(videoId);

  /// The absolute path where [d]'s video file lives (or will live).
  Future<String> filePath(Download d) => _downloader.pathOf(_spot(d));

  /// Hands [d]'s finished file to another app (Android's "Open with"), with
  /// the subtitles still beside it, [preferred]'s language first; null shows
  /// none. [nameOf] is what a player calls a language.
  Future<bool> openWith(
    Download d, {
    String? title,
    String? preferred,
    String Function(String language)? nameOf,
  }) async {
    final path = await filePath(d);
    final folder = p.dirname(path);
    final there = [
      for (final s in d.subtitles)
        if (File(p.join(folder, s.fileName)).existsSync()) s,
    ];
    return _downloader.openWith(
      path,
      title: title,
      // As in our player: a missing language means none, never another
      showSubtitles: there.any((s) => s.language == preferred),
      subtitles: [
        for (final first in [true, false])
          for (final s in there)
            if ((s.language == preferred) == first)
              (
                path: p.join(folder, s.fileName),
                name: nameOf?.call(s.language) ?? s.language,
              ),
      ],
    );
  }

  /// The running downloads' progress, by video ID.
  Stream<Map<String, DownloadProgress>> watchProgress() {
    StreamSubscription<void>? changes;
    late final StreamController<Map<String, DownloadProgress>> out;
    out = StreamController(
      onListen: () {
        out.add(Map.of(_progress));
        changes = _progressChanges.stream.listen(
          (_) => out.add(Map.of(_progress)),
        );
      },
      onCancel: () => changes?.cancel(),
    );
    return out.stream;
  }

  /// Starts the engine and catches up with what happened while the app was
  /// closed. Called once, at startup.
  Future<void> start(DownloadNotices notices) async {
    if (_started) return;
    _started = true;
    _startedAt = _clock();
    _eventsSub = _downloader.events.listen(
      (e) => unawaited(_serial(() => _onEvent(e))),
    );
    _notices = notices;
    try {
      StartRecord.instance.step(StartStep.downloads);
      final root = await _root();
      final partial = await platformPartialDir(root);
      await _downloader.start(partialDir: partial);
      _partialRoot = root.directory;
      await _downloader.setNotices(notices);
      await _keepHidden();
      // Migrate Phase 6 downloads from app-private Downloads into public
      // Movies/Cinemakom on Android (docs/DOWNLOADS.md §5.6): finished ones
      // move, unfinished ones start over in the new folder.
      final legacy = _legacyRoot = await legacyAndroidDownloadRoot();
      if (legacy != null && root.baseDirectory == 'root') {
        await _serial(() async {
          final result = await migrateLegacyDownloads(
            store: _store,
            legacyRoot: legacy,
            targetRoot: root.directory,
            pathOf: (d) => _downloader.pathOf(_spot(d)),
            onMoved: scanMediaFile,
            cancelTask: _cancelTask,
          );
          for (final id in result.restarted) {
            _resumeLater(
              id,
              forceRestart: true,
              when: (d) => d.status == DownloadStatus.failed,
            );
          }
        });
      }
      _lastReconcileAt = _clock();
      await _serial(() => _reconcile(initial: true));
    } on Object catch (e, stack) {
      // Startup never fails because of downloads; they show as failed.
      _log('failed to start: $e\n$stack');
    }
    // Only once the engine runs: the first answer (online) may resume
    // downloads that waited for a connection while the app was closed.
    if (!_disposed) {
      _connectivitySub = _connectivity.onChanged.listen(
        (online) => unawaited(_serial(() => _onConnectivity(online))),
      );
      if (_reach case final reach?) {
        _reachSub = reach.changes.listen(_onReach);
        _onReach(reach.value);
      }
      if (quietLimit case final limit?) {
        _quietTimer = Timer.periodic(limit ~/ 6, (_) {
          if (_inFront()) unawaited(_serial(() => _checkQuiet(limit)));
        });
      }
    }
  }

  Future<void> setNotices(DownloadNotices notices) {
    _notices = notices;
    return _downloader.setNotices(notices);
  }

  /// Whether [videoId]'s downloaded file is there but Android refuses to
  /// open it: a download from before a reinstall, until the user allows the
  /// folder ([allowFolder], docs/DOWNLOADS.md §5.6b).
  Future<bool> isLocked(String videoId) async {
    final d = await _store.get(videoId);
    if (d == null || d.status != DownloadStatus.complete) return false;
    return await _noMedia.linkTo(await filePath(d)) == null;
  }

  /// Whether any of [videoIds] [isLocked].
  Future<bool> anyLocked(Iterable<String> videoIds) async {
    for (final id in videoIds) {
      if (await isLocked(id)) return true;
    }
    return false;
  }

  /// [videoId]'s downloaded file and subtitles, when it's complete, the
  /// file is still there and the app may open it.
  Future<LocalPlayback?> playable(String videoId) async {
    final d = await _store.get(videoId);
    if (d == null || d.status != DownloadStatus.complete) return null;
    final path = await _downloader.pathOf(_spot(d));
    if (!await File(path).exists()) {
      _markMissing(videoId);
      return null;
    }
    _clearMissing(videoId);
    final link = await _noMedia.linkTo(path);
    if (link == null) {
      _log('$videoId is on the device, but Android refuses to open it');
      return null;
    }
    final dir = p.dirname(path);
    return LocalPlayback(
      path: path,
      link: link,
      quality: d.quality,
      subtitles: [
        for (final s in d.subtitles)
          if (File(p.join(dir, s.fileName)).existsSync())
            if (await _noMedia.linkTo(p.join(dir, s.fileName)) case final link?)
              SubtitleTrack(
                url: link.toString(),
                languageCode: s.language,
                format:
                    SubtitleFormat.values.asNameMap()[s.format] ??
                    SubtitleFormat.srt,
              ),
      ],
    );
  }

  /// The downloaded episodes of [titleId] whose files are there, in order,
  /// for playing offline.
  Future<List<Episode>> downloadedEpisodes(String titleId) async {
    final episodes = [
      for (final d in await _store.all())
        if (d.titleId == titleId &&
            d.status == DownloadStatus.complete &&
            !_missing.contains(d.videoId))
          ?d.asEpisode,
    ]..sort(byEpisode);
    return episodes;
  }
}

final downloadStoreProvider = Provider<DownloadStore>(
  (ref) => DriftDownloadStore(ref.watch(appDatabaseProvider)),
);

/// Where new downloads go, asked at each download (the desktop folder can
/// change). Tests point it at a temporary folder.
final downloadRootProvider = Provider<Future<DownloadRoot> Function()>(
  (ref) =>
      () => platformDownloadRoot(ref.read(settingsProvider).downloadFolder),
);

/// The download folder's `.nomedia` (docs/DOWNLOADS.md §5.6a). Tests stand
/// in for the platform channel.
final noMediaFolderProvider = Provider<NoMediaFolder>(
  (ref) => const NoMediaFolder(),
);

/// Ranges per download (docs/DOWNLOADS.md §13.10, §13.12): 4 on every
/// platform, one download at a time (the owner, 2026-12-09, §2 decision
/// 16), unless the user picked another number (§13.31, decision 19).
/// `--dart-define=CINEMAKOM_DOWNLOAD_RANGES=N` sets it for a test, over the
/// setting (1: one connection, two downloads at a time).
final int downloadRanges = _testRanges ?? DownloadConnections.standard.count;

final int? _testRanges = switch (const int.fromEnvironment(
  'CINEMAKOM_DOWNLOAD_RANGES',
)) {
  > 0 && final n => n,
  _ => null,
};

final downloaderProvider = Provider<Downloader>(
  (ref) => BackgroundFileDownloader(chunks: downloadRanges),
);

/// Downloads for the whole app session (never disposed: it follows the
/// engine's events). Tests override [downloadStoreProvider] and
/// [downloaderProvider].
/// Checks finished downloads on a background isolate (§13.2 rule 12).
/// Overridden in widget tests, whose fake clock never lets an isolate answer.
final fileCheckProvider = Provider<StartFileCheck>((ref) => FileCheck.start);

/// Whether the app is the one on screen (unknown counts as yes).
bool _appInFront() {
  final state = SchedulerBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

final downloadsRepositoryProvider = Provider<DownloadsRepository>((ref) {
  final repo = DownloadsRepository(
    store: ref.watch(downloadStoreProvider),
    downloader: ref.watch(downloaderProvider),
    // Not gated by `Reachability` (docs/OFFLINE.md O7)
    media: MediaRepository(ref.watch(apiClientProvider).ungated),
    api: ref.watch(apiClientProvider).ungated,
    root: ref.watch(downloadRootProvider),
    connectivity: ref.watch(connectivityMonitorProvider),
    // docs/DOWNLOADS.md §13.23, fault 4 and §13.37: the ranges retry unseen.
    quietLimit: const Duration(seconds: 90),
    quietOnReturn: isAndroid ? const Duration(seconds: 20) : null,
    inFront: isAndroid ? _appInFront : null,
    reach: ref.watch(reachabilityProvider),
    posters: ref.watch(savedPostersProvider),
    styledSubtitles: !isAndroid,
    hideFromGallery:
        ref.read(settingsProvider).downloadsInGallery ==
        DownloadsInGallery.hide,
    noMedia: ref.watch(noMediaFolderProvider),
    // Read for each download as it starts.
    ranges: () =>
        _testRanges ?? ref.read(settingsProvider).downloadConnections.count,
    fileCheck: ref.watch(fileCheckProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final downloadsProvider = StreamProvider<List<Download>>(
  (ref) => ref.watch(downloadsRepositoryProvider).watchAll(),
);

final downloadProgressProvider = StreamProvider<Map<String, DownloadProgress>>(
  (ref) => ref.watch(downloadsRepositoryProvider).watchProgress(),
);

/// Changes when a deleted download's files are gone: what reads free space
/// watches it beside [downloadsProvider].
final downloadFilesDeletedProvider = StreamProvider<int>(
  (ref) => ref.watch(downloadsRepositoryProvider).watchFilesDeleted(),
);

final downloadMissingProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(downloadsRepositoryProvider).watchMissing(),
);
