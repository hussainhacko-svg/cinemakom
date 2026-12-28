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
  final _directions = <String?, SubtitleDirection>{};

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

  /// The subtitle menu's Direction, for this subtitle language. Kept for
  /// the session, like the delay.
  Future<void> setSubtitleDirection(SubtitleDirection direction) async {
    noteActivity();
    _directions[state.subtitle.languageCode] = direction;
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

  /// C: the next subtitle choice, Off after the last.
  Future<void> nextSubtitle() {
    final options = state.subtitles;
    final i = options.indexWhere((o) => o == state.subtitle);
    return selectSubtitle(options[(i + 1) % options.length]);
  }

  /// Moves the subtitle delay by [step] (the Sync buttons).
  Future<void> nudgeSubtitleDelay(Duration step) =>
      setSubtitleDelay(state.subtitleDelay + step);

  Future<void> selectSubtitle(SubtitleOption option) async {
    _log('subtitle ${subtitleName(option)}');
    noteActivity();
    _chosenSubtitle = option;
    state = state.copyWith(
      subtitle: option,
      subtitleDirection: _directionFor(option),
      subtitleFailed: false,
    );
    await _applySubtitle();
  }

  Future<void> _applySubtitle() async {
    final option = state.subtitle;
    _clearLines();
    final track = option.track;
    if (track != null) unawaited(_readDirection(track));
    unawaited(_directStyled());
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

  /// Positive values show subtitles later. Kept for the session.
  Future<void> setSubtitleDelay(Duration delay) async {
    const limit = Duration(seconds: 60);
    final clamped = delay > limit ? limit : (delay < -limit ? -limit : delay);
    state = state.copyWith(subtitleDelay: clamped);
    await engine.setSubtitleDelay(clamped);
  }
}
