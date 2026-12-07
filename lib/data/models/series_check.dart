import 'playback_models.dart';

/// An episode by its place, (season, episode): a re-upload gets a new ID but
/// isn't a new episode (docs/WATCHED.md §4).
typedef EpisodeKey = (int season, int episode);

Set<EpisodeKey> episodeKeys(Iterable<Episode> episodes) => {
  for (final e in episodes) (e.season, e.episode),
};

/// What is known about a favorite series' episodes.
class SeriesCheck {
  const SeriesCheck({
    required this.seriesId,
    required this.known,
    required this.checkedAt,
    this.fresh = const {},
    this.foundAt,
  });

  final String seriesId;

  /// Episodes that aren't news. Only grows, so a short answer from the API
  /// never makes old episodes look new later.
  final Set<EpisodeKey> known;

  /// New episodes the user hasn't seen listed yet.
  final Set<EpisodeKey> fresh;
  final DateTime checkedAt;

  /// When the last new episode was found.
  final DateTime? foundAt;

  /// [old] after the API answered [fetched]. The first answer with episodes
  /// only fills [known].
  static SeriesCheck after(
    SeriesCheck? old,
    String seriesId,
    Set<EpisodeKey> fetched,
    DateTime now,
  ) {
    if (old == null || old.known.isEmpty) {
      return SeriesCheck(seriesId: seriesId, known: fetched, checkedAt: now);
    }
    final added = fetched.difference(old.known).difference(old.fresh);
    return SeriesCheck(
      seriesId: seriesId,
      known: old.known,
      fresh: old.fresh.union(added),
      checkedAt: now,
      foundAt: added.isEmpty ? old.foundAt : now,
    );
  }

  /// [old] once the user saw the list [shown]: nothing is new.
  static SeriesCheck seen(
    SeriesCheck? old,
    String seriesId,
    Set<EpisodeKey> shown,
    DateTime now,
  ) => SeriesCheck(
    seriesId: seriesId,
    known: {...?old?.known, ...?old?.fresh, ...shown},
    checkedAt: old?.checkedAt ?? now,
    foundAt: old?.foundAt,
  );
}
