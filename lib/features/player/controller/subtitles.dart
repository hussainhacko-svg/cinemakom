part of '../player_controller.dart';

/// The subtitles of [PlayerController]: the lines on screen, their direction
/// (`subtitle_direction.dart`), and the choices of the subtitle menu.
mixin _Subtitles on _PlayerCore {
  /// The same lines as the file has them, before their direction is put
  /// right ([inReadingOrder]).
  List<String> _fileLines = const [];

  /// How the subtitle file [_writtenUrl] has its Arabic lines, once it is
  /// known.
  TextDirection? _written;
  String? _writtenUrl;

  /// The Direction picked for each subtitle language: what puts an Arabic
  /// file right would spoil an English one.
  final _directions = <String, SubtitleDirection>{};

  /// The delay of each track ([SubtitleOption.key]) of the video
  /// [_delaysOf]: how far off a file is says nothing about another.
  final _delays = <String, Duration>{};
  String? _delaysOf;

  /// The language the player last said is missing.
  String? _missingSaid;

  /// The player told the user about [PlayerState.missingSubtitle].
  void missingSubtitleSaid() {
    _missingSaid = state.missingSubtitle;
    state = state.copyWith(clearMissingSubtitle: true);
  }

  /// Reads what was picked before for this title (the track, the
  /// directions) and for [videoId] (the delays). What was picked in this
  /// session wins.
  Future<void> _recallSubtitles(String videoId) async {
    if (_delaysOf != videoId) {
      _delaysOf = videoId;
      _delays.clear();
    }
    final (SubtitleChoice?, Map<String, Duration>) saved;
    try {
      saved = await (
        _library.subtitleChoice(request.item.seriesId),
        _library.subtitleDelays(videoId),
      ).wait;
    } on Object {
      // Settings decide, as for a title never watched.
      return;
    }
    final (choice, delays) = saved;
    _chosenSubtitle ??= choice?.track;
    choice?.directions.forEach((language, direction) {
      _directions.putIfAbsent(
        language,
        () => direction == TextDirection.rtl
            ? SubtitleDirection.rtl
            : SubtitleDirection.ltr,
      );
    });
    if (_delaysOf != videoId) return;
    delays.forEach((track, delay) => _delays.putIfAbsent(track, () => delay));
  }

  void _saveChoice() => unawaited(
    _library
        .saveSubtitleChoice(
          request.item.seriesId,
          SubtitleChoice(
            track: _chosenSubtitle,
            directions: {
              for (final e in _directions.entries) e.key: ?e.value.forced,
            },
          ),
        )
        .catchError((Object _) {}),
  );

  Duration _delayFor(SubtitleOption option) =>
      _delays[option.key] ?? Duration.zero;

  void _onSubtitleError() {
    _clearLines();
    state = state.copyWith(
      subtitle: const SubtitleOption.off(),
      subtitleFailed: true,
    );
  }

  void _onSubtitleText(List<String> lines) {
    _fileLines = state.subtitle.isOff || state.subtitle.isStyled
        ? const <String>[]
        : [
            for (final l in lines)
              if (l.trim().isNotEmpty) l.trim(),
          ];
    _showLines();
  }

  void _clearLines() {
    _fileLines = const [];
    subtitleLines.value = const [];
  }

  /// Shows [_fileLines]: in reading order, or as they are when the user
  /// picked a direction (the layer then lays them out that way).
  void _showLines() {
    final shown = state.subtitleDirection == SubtitleDirection.auto
        ? [for (final l in _fileLines) inReadingOrder(l, file: _written)]
        : _fileLines;
    if (!listEquals(shown, subtitleLines.value)) subtitleLines.value = shown;
  }

  SubtitleDirection _directionFor(SubtitleOption option) =>
      _directions[option.languageCode] ?? SubtitleDirection.auto;

  /// The subtitle menu's Direction, for this title's subtitles in this
  /// language.
  Future<void> setSubtitleDirection(SubtitleDirection direction) async {
    final language = state.subtitle.languageCode;
    if (language == null) return;
    noteActivity();
    _directions[language] = direction;
    _saveChoice();
    state = state.copyWith(subtitleDirection: direction);
    _showLines();
    await _directStyled();
  }

  /// Direction's next choice (the TV's row).
  Future<void> nextSubtitleDirection() {
    const all = SubtitleDirection.values;
    return setSubtitleDirection(
      all[(state.subtitleDirection.index + 1) % all.length],
    );
  }

  /// Finds out how [track]'s file has its lines. Until then, and when the
  /// file can't be read, each line is judged by itself.
  Future<void> _readDirection(SubtitleTrack track) async {
    if (_writtenUrl == track.url) return;
    _writtenUrl = track.url;
    _written = null;
    TextDirection? written;
    try {
      written = writtenDirection(
        await ref.read(subtitleFileProvider)(track.url),
      );
    } on Object {
      // The engine reports a file it can't load. Asked again next time.
      if (_writtenUrl == track.url) _writtenUrl = null;
      return;
    }
    if (!ref.mounted || _writtenUrl != track.url || written == null) return;
    _log('subtitle file is written ${written.name}');
    _written = written;
    _showLines();
    await _directStyled();
  }

  /// libass lays every line out left to right unless told otherwise, which
  /// is how most styled files were made. The ones in reading order need
  /// right to left.
  Future<void> _directStyled() async {
    if (!state.subtitle.isStyled) return;
    await engine.setStyledSubtitleDirection(
      state.subtitleDirection.forced ??
          (_written == TextDirection.rtl ? TextDirection.rtl : null),
    );
  }

  /// C: the next subtitle choice, Off after the last. Nothing while there is
  /// nothing to choose (still loading, or a video without subtitles): that
  /// would be remembered as Off.
  Future<void> nextSubtitle() async {
    final options = state.subtitles;
    if (options.length < 2) return;
    final i = options.indexWhere((o) => o == state.subtitle);
    return selectSubtitle(options[(i + 1) % options.length]);
  }

  /// Moves the subtitle delay by [step] (the Sync buttons).
  Future<void> nudgeSubtitleDelay(Duration step) =>
      setSubtitleDelay(state.subtitleDelay + step);

  Future<void> selectSubtitle(SubtitleOption option) async {
    _log('subtitle ${subtitleName(option)}');
    noteActivity();
    _chosenSubtitle = option.key;
    _saveChoice();
    state = state.copyWith(
      subtitle: option,
      subtitleDirection: _directionFor(option),
      subtitleDelay: _delayFor(option),
      subtitleFailed: false,
      clearMissingSubtitle: true,
    );
    await _applySubtitle();
  }

  Future<void> _applySubtitle() async {
    final option = state.subtitle;
    _clearLines();
    final track = option.track;
    if (track != null) unawaited(_readDirection(track));
    unawaited(_directStyled());
    unawaited(engine.setSubtitleDelay(state.subtitleDelay));
    await engine.setSubtitle(
      track == null
          ? null
          : EngineSubtitle(
              uri: track.url,
              language: track.languageCode,
              title: track.name,
              styled: track.isStyled,
            ),
    );
  }

  /// Positive values show subtitles later. Kept for this track of this video.
  Future<void> setSubtitleDelay(Duration delay) async {
    const limit = Duration(seconds: 60);
    final clamped = delay > limit ? limit : (delay < -limit ? -limit : delay);
    state = state.copyWith(subtitleDelay: clamped);
    if (!state.subtitle.isOff) {
      final track = state.subtitle.key;
      _delays[track] = clamped;
      unawaited(
        _library
            .saveSubtitleDelay(state.videoId, track, clamped)
            .catchError((Object _) {}),
      );
    }
    await engine.setSubtitleDelay(clamped);
  }
}
