import '../../core/storage/preferences.dart';
import '../../data/models/playback_models.dart';

/// One entry of the subtitle menu: off, a plain track, or the styled
/// ("Arabic (styled)") ASS track (PLAYER.md §7.2).
class SubtitleOption {
  const SubtitleOption.off() : track = null;
  const SubtitleOption(SubtitleTrack this.track);

  final SubtitleTrack? track;

  bool get isOff => track == null;
  bool get isStyled => track?.isStyled ?? false;
  String? get languageCode => track?.languageCode;

  /// The kind of choice, the same in every episode: `off`, `ar`,
  /// `ar/styled`… Saved in the library, so never change what it says.
  String get key => switch (track) {
    null => 'off',
    final t => t.isStyled ? '${t.languageCode}/styled' : t.languageCode,
  };

  @override
  bool operator ==(Object other) =>
      other is SubtitleOption && other.track?.url == track?.url;

  @override
  int get hashCode => track?.url.hashCode ?? 0;

  @override
  String toString() => isOff ? 'SubtitleOption.off' : 'SubtitleOption($track)';
}

/// The menu: Off, the plain tracks (Arabic, English, then others), then the
/// styled tracks.
List<SubtitleOption> subtitleOptions(List<SubtitleTrack> tracks) {
  int rank(SubtitleTrack t) =>
      (t.isStyled ? 10 : 0) +
      switch (t.languageCode) {
        'ar' => 0,
        'en' => 1,
        _ => 2,
      };
  final picked = oneTrackPerLanguage(tracks)
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  return [
    const SubtitleOption.off(),
    for (final t in picked) SubtitleOption(t),
  ];
}

/// The default choice from Settings. A missing language means Off: never a
/// silent switch to the other language. Plain Arabic stays the default
/// over the styled track.
SubtitleOption pickSubtitle(
  List<SubtitleOption> options,
  SubtitlePreference preference,
) {
  final code = switch (preference) {
    SubtitlePreference.arabic => 'ar',
    SubtitlePreference.english => 'en',
    SubtitlePreference.off => null,
  };
  if (code == null) return const SubtitleOption.off();
  return options.firstWhere(
    (o) => o.languageCode == code && !o.isStyled,
    orElse: () => const SubtitleOption.off(),
  );
}

/// The one of [options] that is the kind picked before
/// ([SubtitleOption.key]), when this video has it.
SubtitleOption? carryOver(List<SubtitleOption> options, String picked) =>
    options.where((o) => o.key == picked).firstOrNull;
