import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../data/models/media_item.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/library_repository.dart';

/// What the "Watched…" button offers for a season (docs/WATCHED.md §3).
/// [one] is for TV, where the episode rows have no check of their own.
enum WatchedAction { season, upTo, one, seasonUnwatched }

String watchedActionLabel(AppLocalizations l10n, WatchedAction a) =>
    switch (a) {
      WatchedAction.season => l10n.markSeasonWatched,
      WatchedAction.upTo => l10n.markWatchedUpTo,
      WatchedAction.one => l10n.markOneEpisode,
      WatchedAction.seasonUnwatched => l10n.markSeasonUnwatched,
    };

bool isWatched(Map<String, WatchProgress> watched, Episode e) =>
    watched[e.id]?.isFinished ?? false;

/// The actions that would change something in [season].
List<WatchedAction> watchedActions(
  List<Episode> season,
  Map<String, WatchProgress> watched, {
  bool one = false,
}) => [
  if (season.any((e) => !isWatched(watched, e))) WatchedAction.season,
  WatchedAction.upTo,
  if (one) WatchedAction.one,
  if (season.any((e) => watched.containsKey(e.id)))
    WatchedAction.seasonUnwatched,
];

/// [all]'s episodes (sorted) up to [last], earlier seasons included.
List<Episode> episodesUpTo(List<Episode> all, Episode last) {
  final i = all.indexWhere((e) => e.id == last.id);
  return i < 0 ? [last] : all.sublist(0, i + 1);
}

/// Counts the marks. An episode list follows the episode watched last, which
/// a mark can change, so lists on screen listen and stay where they are.
class EpisodeMarks extends Notifier<int> {
  @override
  int build() => 0;

  void add() => state++;
}

final episodeMarksProvider = NotifierProvider<EpisodeMarks, int>(
  EpisodeMarks.new,
);

/// Marks [episodes] of [series] as watched, or forgets them.
Future<WatchedChange> setEpisodesWatched(
  WidgetRef ref,
  MediaItem series,
  List<Episode> episodes, {
  required bool watched,
}) {
  ref.read(episodeMarksProvider.notifier).add();
  final library = ref.read(libraryRepositoryProvider);
  return watched
      ? library.markWatched(series, episodes: episodes)
      : library.markUnwatched(series.seriesId, [
          for (final e in episodes) e.id,
        ]);
}

/// Marks the movie [item] as watched, or forgets it.
Future<WatchedChange> setMovieWatched(
  WidgetRef ref,
  MediaItem item, {
  required bool watched,
}) {
  final library = ref.read(libraryRepositoryProvider);
  return watched
      ? library.markWatched(item)
      : library.markUnwatched(item.id, [item.id]);
}
