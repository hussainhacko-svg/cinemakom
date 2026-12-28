part of '../downloads_repository.dart';

/// What every part of [DownloadsRepository] needs: its parts, its settings,
/// what this session knows about each download, and the small steps they
/// share. Below them, what one part asks of another.
abstract class _DownloadsCore {
  _DownloadsCore({
    required this._store,
    required this._downloader,
    required this._media,
    required this._api,
    required this._root,
    ConnectivityMonitor? connectivity,
    DownloadsJanitor? janitor,
    StartFileCheck? fileCheck,
    this.styledSubtitles = true,
    this._hideFromGallery = false,
    this._noMedia = const NoMediaFolder(),
    this._ranges,
    this._reach,
    this._posters,
    DateTime Function()? clock,
    Duration Function()? elapsed,
    this.progressSaveInterval = const Duration(seconds: 2),
    this.stallGuardDuration = const Duration(seconds: 8),
    this.rescheduleGrace = const Duration(seconds: 6),
    this.reconcileCooldown = const Duration(seconds: 5),
    this.serverRetryBaseDelay = const Duration(seconds: 2),
    this.systemStopRetryDelay = const Duration(seconds: 5),
    this.userPauseGrace = const Duration(seconds: 3),
    this.quietLimit,
    this.quietOnReturn,
    bool Function()? inFront,
    this.internalCancelWindow = const Duration(seconds: 30),
    this.reconnectRetryBaseDelay = const Duration(seconds: 5),
    this.slowRetryDelays = const [
      Duration(minutes: 2),
      Duration(minutes: 5),
      Duration(minutes: 10),
      Duration(minutes: 20),
      Duration(minutes: 30),
    ],
  }) : _clock = clock ?? DateTime.now,
       _elapsed = elapsed ?? _stopwatch(),
       _connectivity = connectivity ?? const AlwaysOnlineConnectivity(),
       _janitor = janitor ?? DownloadsJanitor(clock: clock),
       _inFront = inFront ?? _always,
       _startCheck = fileCheck ?? FileCheck.start;

  /// Checks a finished file (§13.2 rule 12); one at most per download.
  final StartFileCheck _startCheck;

  final _checks = <String, FileCheck>{};

  final DownloadStore _store;

  final Downloader _downloader;

  final MediaRepository _media;

  final ApiClient _api;

  final Future<DownloadRoot> Function() _root;

  final DateTime Function() _clock;

  /// Settings → Downloads → Gallery and video apps on Android phones and
  /// tablets (docs/DOWNLOADS.md §5.6a).
  bool _hideFromGallery;

  final NoMediaFolder _noMedia;

  /// Settings → Downloads → Download speed: the ranges of a download that
  /// starts now ([DownloadJob.ranges]); null leaves it to the engine.
  final int? Function()? _ranges;

  /// A monotonic clock for the short in-memory windows ([userPauseGrace],
  /// [internalCancelWindow]); [_clock] dates the rows.
  final Duration Function() _elapsed;

  final ConnectivityMonitor _connectivity;

  /// Whether Cinemana can be reached: one more reason to wait, and to go on
  /// (docs/OFFLINE.md §4.8). `null`: only the network counts.
  final Reachability? _reach;

  /// Where the posters are kept; `null`: nowhere.
  final SavedPosters? _posters;

  final DownloadsJanitor _janitor;

  /// Minimum interval between persisting running progress to the database.
  final Duration progressSaveInterval;

  /// A running download that gets no bytes for this long while the network
  /// is up is paused (its bytes kept) and resumed with a fresh URL; `null`
  /// leaves it to the engine. On desktop the ranges retry inside the engine,
  /// unseen, and a resume right after the network came back could leave a
  /// range never running again: the download waited, "running", for good
  /// (docs/DOWNLOADS.md §13.23, fault 4).
  final Duration? quietLimit;

  /// The same for the moment the app comes back to the front (or Downloads
  /// opens): shorter, since the user is looking. An Android TV asleep cuts
  /// the app's network a few minutes in (Low Power Standby), while Android
  /// still calls it connected: the ranges' retries had grown to 512 s, so
  /// the row said "19 MB/s" over a download that stood still for minutes
  /// after the TV woke (docs/DOWNLOADS.md §13.37). `null`: no such check.
  final Duration? quietOnReturn;

  /// Whether the app is in front. [quietLimit]'s watch runs only then: in
  /// the background Android may be blocking its network, and a resume would
  /// only fail again.
  final bool Function() _inFront;

  /// The bytes each running download had when they last grew, and when.
  final _bytesSeen = <String, (int, Duration)>{};

  /// When [_retryReconnect]'s tries ran out, per download.
  final _gaveUpAt = <String, Duration>{};

  /// How long an engine `paused` the app didn't ask for waits for the next
  /// run before the engine is asked again (rule 4). Foreground mode leaves
  /// no time limits, so such a pause is nearly always the notification's
  /// Pause button: still paused then means paused by the user; unknown to
  /// the engine means [DownloadProblem.interrupted].
  final Duration stallGuardDuration;

  /// How long startup reconcile waits for `background_downloader`'s 5 s
  /// `rescheduleKilledTasks` before marking unknown active tasks interrupted.
  final Duration rescheduleGrace;

  /// Minimum time between automatic lifecycle/screen reconciles.
  final Duration reconcileCooldown;

  /// Initial backoff for automatic HTTP 5xx retries (2 s, 4 s, 8 s).
  final Duration serverRetryBaseDelay;

  /// How long after Android stopped a download's job, the network still up,
  /// it continues ([_scheduleSystemStopRetry]).
  final Duration systemStopRetryDelay;

  /// After the app pauses a task, how long the engine's last progress and
  /// `running` events (sent while it stops) are ignored. Later ones mean
  /// the task runs again, e.g. resumed from the notification (rule 2).
  final Duration userPauseGrace;

  /// How long after the app cancels a task its `canceled` event is taken as
  /// the app's own. Any other `canceled` is the notification's Cancel.
  final Duration internalCancelWindow;

  /// First wait before asking again for a fresh URL when the network came
  /// back but the API isn't reachable yet (5 s, 10 s, 20 s, …).
  final Duration reconnectRetryBaseDelay;

  /// After a download fails for a reason that may pass (connection,
  /// interruption, server), how long until it continues by itself, then
  /// again, while the app runs. On a slow or flaky connection the engine's
  /// own 10 retries are spent in about 17 minutes; these keep a big file
  /// going from its partial file for hours more (docs/DOWNLOADS.md §5.5).
  final List<Duration> slowRetryDelays;

  /// Whether styled (ASS) subtitles are saved too: the player can draw them
  /// everywhere but on Android (PLAYER.md §2, decision 7).
  final bool styledSubtitles;

  /// Engine events, the user's actions and startup all read a row and
  /// write it back, so they run one at a time: a late progress event must
  /// never turn a finished download back into a running one.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _queue.then((_) => work());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  final _progress = <String, DownloadProgress>{};

  final _progressChanges = StreamController<void>.broadcast();

  final _missing = <String>{};

  final _missingChanges = StreamController<void>.broadcast();

  final _filesDeleted = StreamController<int>.broadcast();

  final _waitedBehind = StreamController<void>.broadcast();

  /// The network went while the app was behind, with a download unfinished,
  /// and nothing has said since that it went on by itself.
  var _cutBehind = false;

  /// When the app last came to the front ([cameToFront]).
  Duration? _frontAt;

  final _lastProgressSavedAt = <String, DateTime>{};

  DownloadNotices? _notices;

  /// Tasks currently being paused by the user or connectivity handler, so
  /// the engine's matching `paused` event is recognized as intentional.
  final _pendingUserPause = <String>{};

  final _pendingNetworkPause = <String>{};

  /// When the app last paused each task ([userPauseGrace]) and cancelled it
  /// ([internalCancelWindow]), on [_elapsed].
  final _appPausedAt = <String, Duration>{};

  final _internalCancelAt = <String, Duration>{};

  /// Fresh-URL attempts after the network came back, by task.
  final _reconnectAttempts = <String, int>{};

  /// Slow retries after a passing failure, by task, and when each download
  /// last continued by itself (on [_elapsed]).
  final _slowRetries = <String, int>{};

  final _autoContinuedAt = <String, Duration>{};

  /// What the connectivity monitor said last (online until it says not).
  bool _online = true;

  /// Cinemana can't be reached on this network, though there is one. Only
  /// while the app is in front: behind, Android may give it no network while
  /// the engine's runs have it (docs/DOWNLOADS.md §13.28), and nothing asks
  /// Cinemana again.
  bool get _cinemanaAway => _inFront() && (_reach?.value.isAway ?? false);

  /// A download got no answer: only this one, or Cinemana? Nothing else may
  /// ask while the app sits idle.
  void _suspectCinemana() {
    if (_online && _inFront()) _reach?.suspect();
  }

  /// Tries made while [_cinemanaAway], per download ([_tryAgainAway]).
  final _awayTries = <String, int>{};

  /// The Phase 6 download folder (app-private, Android), swept as private.
  String? _legacyRoot;

  /// Tasks already auto-retried once for expired link / timeout / restart.
  final _autoRetried = <String>{};

  final _timeoutRetried = <String>{};

  final _restartRetried = <String>{};

  final _changedRetried = <String>{};

  final _serverRetries = <String, int>{};

  /// Active timers (cancelled in [dispose] so tests never leak timers).
  final _stallTimers = <String, Timer>{};

  final _retryTimers = <String, Timer>{};

  Timer? _rescheduleTimer;

  bool _started = false;

  bool _disposed = false;

  DateTime? _startedAt;

  DateTime? _lastReconcileAt;

  void _log(String message) => logEvent('downloads', message);

  void _setMissing(Set<String> next) {
    if (_disposed) return;
    if (_missing.length == next.length && _missing.containsAll(next)) return;
    _missing
      ..clear()
      ..addAll(next);
    _missingChanges.add(null);
  }

  void _markMissing(String videoId) {
    if (_disposed) return;
    if (_missing.add(videoId)) _missingChanges.add(null);
  }

  void _clearMissing(String videoId) {
    if (_disposed) return;
    if (_missing.remove(videoId)) _missingChanges.add(null);
  }

  void _setProgress(String id, DownloadProgress? value) {
    if (_disposed) return;
    if (value == null) {
      if (_progress.remove(id) == null) return;
    } else {
      _progress[id] = value;
    }
    _progressChanges.add(null);
  }

  int _currentBytes(Download d) {
    final p = _progress[d.videoId];
    final total = p?.expectedBytes ?? d.totalBytes;
    if (p != null && total != null && total > 0) {
      return (total * p.fraction).round().clamp(0, total);
    }
    return d.downloadedBytes;
  }

  void _clearTimers(String id) {
    _stallTimers.remove(id)?.cancel();
    _retryTimers.remove(id)?.cancel();
  }

  void _clearRetryCounters(String id) {
    _autoRetried.remove(id);
    _timeoutRetried.remove(id);
    _restartRetried.remove(id);
    _changedRetried.remove(id);
    _serverRetries.remove(id);
    _reconnectAttempts.remove(id);
    _slowRetries.remove(id);
    _awayTries.remove(id);
  }

  /// Forgets what this session knew about [id] once its row is gone or done.
  void _forget(String id) {
    _clearTimers(id);
    _clearRetryCounters(id);
    _lastProgressSavedAt.remove(id);
    _appPausedAt.remove(id);
  }

  bool _within(Map<String, Duration> at, String id, Duration window) {
    final t = at[id];
    return t != null && _elapsed() - t < window;
  }

  /// The app paused [id] moments ago: the engine may still be stopping.
  bool _stopping(String id) => _within(_appPausedAt, id, userPauseGrace);

  /// [d] was paused by the user and the engine hasn't said it took the pause.
  bool _pauseNotTaken(Download d) =>
      d.status == DownloadStatus.paused &&
      d.pausedByUser &&
      _downloader.pauseUnconfirmed(d.videoId);

  /// Cancels [id] in the engine, remembering it was the app's own cancel so
  /// its `canceled` event doesn't delete the row (rule 1 still removes the
  /// engine's task, resume data and record).
  Future<void> _cancelTask(String id) async {
    await _stopCheck(id);
    _internalCancelAt[id] = _elapsed();
    await _downloader.cancel(id);
  }

  /// [_cancelTask], keeping the task's resume data ([Downloader.stop]).
  Future<void> _stopTask(String id) async {
    await _stopCheck(id);
    _internalCancelAt[id] = _elapsed();
    await _downloader.stop(id);
  }

  /// The download folder the engine's partial files go with (desktop).
  String? _partialRoot;

  /// The files every other row holds or will hold: a download's file only
  /// appears when it finishes, so the disk alone would hand its name out
  /// again, and two rows on one file overwrite and delete each other.
  Future<Set<String>> _takenPaths(String exceptVideoId) async => {
    for (final d in await _store.all())
      if (d.videoId != exceptVideoId)
        takenKey(await _downloader.pathOf(_spot(d))),
  };

  Future<void> _keepHidden();
  Future<Download?> get(String videoId);
  void _armStallGuard(String id);
  Future<void> _checkQuiet(Duration limit);
  Future<void> _continueFailed(String why);
  void _retryReconnect(String id);
  void _tryAgainAway(String id);
  Future<void> savePosters();
  Future<JanitorReport> _sweep({Set<String> exclude = const {}});
  Future<void> _restoreMissingSubtitles(Download d, String videoPath);
  Future<void> download(
    MediaItem item, {
    Episode? episode,
    required VideoSource source,
    int? bytes,
  });
  Future<void> _addSubtitles(Download d);
  Future<int?> sizeOf(VideoSource source);
  DownloadJob _job(Download d, String url);
  DownloadTaskNotice? _taskNotice(Download d, String displayName);
  Future<List<DownloadedSubtitle>> _saveSubtitles(
    String videoId,
    FileSpot spot,
    String stem,
  );
  Future<void> pause(String videoId);
  Future<ResumeOutcome> resume(String videoId, {VideoSource? switchTo});
  void _resumeLater(
    String videoId, {
    required bool Function(Download) when,
    bool forceRestart = false,
  });
  Future<void> _dropSubtitles(Download d, List<DownloadedSubtitle> saved);
  Future<bool> _delete(String videoId);
  Future<void> _complete(Download d);
  Future<void> _stopCheck(String videoId);
  Future<void> _failed(Download d, DownloaderStatus e);
  Future<void> _failFromStatus(Download d, DownloaderStatus e);
  Future<bool> _waitForConnection(Download d, String why);
  Future<void> _fail(Download d, DownloadProblem problem);
}

bool _always() => true;

Duration Function() _stopwatch() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}

FileSpot _spot(Download d) =>
    FileSpot(d.baseDirectory, d.directory, d.fileName);
