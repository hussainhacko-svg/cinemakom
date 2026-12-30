part of '../player_controller.dart';

/// What every part of [PlayerController] needs: the engine, where playback
/// is, and what the user chose. Below them, what one part asks of another.
abstract class _PlayerCore extends Notifier<PlayerState> {
  _PlayerCore(this.request);

  final PlaybackRequest request;

  late final PlayerEngine engine;
  late final LibraryRepository _library;

  /// The playhead. Kept out of [state] so only the seek bar and the clock
  /// repaint every tick.
  final position = ValueNotifier<Duration>(Duration.zero);

  /// The end of the buffered range.
  final buffered = ValueNotifier<Duration>(Duration.zero);

  /// The current lines of a plain subtitle track (empty for styled tracks,
  /// which libass draws into the frame).
  final subtitleLines = ValueNotifier<List<String>>(const []);

  /// Bumped by every load; async work from an older load is dropped.
  int _session = 0;
  bool _userPaused = false;
  int _stallTicks = 0;
  int _attempt = 0;
  Duration? _recoveredAt;
  bool _recovering = false;

  /// Playing a downloaded file: no stream URLs to refresh (Phase 6).
  bool _local = false;

  /// Between a load starting and the new file being opened, the old file
  /// may still play: its positions must not become the new start point.
  bool _switching = false;

  /// The last position known to play, for reopening after a failure.
  Duration _resumeAt = Duration.zero;

  /// The video was already watched when it opened, and this viewing hasn't
  /// been saved yet: a short look doesn't un-watch it (docs/WATCHED.md §3).
  bool _alreadyWatched = false;

  /// A file opening at a later point (a quality switch, a resume, a
  /// recovery): until it gets there both engines report about 0 (mpv until
  /// the file has loaded, ExoPlayer until its seek), which would show the
  /// video as restarted for a few seconds. Those positions are skipped; from
  /// [PlayerController._landingFloor] on they're real, so a stream that does
  /// start from the beginning still shows it.
  bool _landing = false;

  /// Session choices: they win over Settings for the next episodes.
  int? _chosenHeight;

  /// The subtitle picked for this title ([SubtitleOption.key]), now or the
  /// last time it was watched.
  String? _chosenSubtitle;

  MediaRepository get _repo => ref.read(mediaRepositoryProvider);

  /// A line in the log, at the playback position.
  void _log(String what) =>
      logEvent('player', '$what @ ${formatClock(position.value)}');

  bool _isCurrent(int session) => ref.mounted && session == _session;

  Future<void> _load(String videoId, {Episode? episode});
  Future<void> _openCurrent(int session, {required Duration start});
  void _fail(Object error);
  void noteActivity();
  void saveProgress();

  /// Moves the playhead, whoever asked: a jump of the user's goes through
  /// [PlayerController.seek].
  Future<void> _seekTo(Duration to, {bool exact = false});
  Future<void> selectQuality(VideoSource source);
  Future<void> playEpisode(Episode episode);
}
