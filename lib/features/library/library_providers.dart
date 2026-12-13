import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/reachability_providers.dart';
import '../../data/models/media_item.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/media_repository.dart';
import '../details/details_providers.dart';
import '../downloads/download_flow.dart';

/// One Continue watching card: where a title was left, and for a series
/// whose newest episode is finished, the episode to watch next.
class ContinueEntry {
  const ContinueEntry(this.progress, {this.upNext});

  final WatchProgress progress;

  /// Set when [progress] is a finished episode.
  final Episode? upNext;

  /// The movie or episode it plays.
  String get videoId => upNext?.id ?? progress.videoId;
}

/// What a Continue watching entry plays: where it was left (the player
/// resumes by itself), or the next episode.
PlaybackRequest continueRequest(ContinueEntry entry) {
  final p = entry.progress;
  return entry.upNext != null
      ? PlaybackRequest(item: p.item, episode: entry.upNext)
      : PlaybackRequest(item: p.item, episodeId: p.isSeries ? p.videoId : null);
}

/// The episode after [videoId] in a sorted episode list (across seasons),
/// or `null` when it is the last one or unknown.
Episode? episodeAfter(List<Episode> episodes, String videoId) {
  final i = episodes.indexWhere((e) => e.id == videoId);
  return i < 0 || i + 1 >= episodes.length ? null : episodes[i + 1];
}

/// The episode after the finished [p].
Episode? _nextOf(SeriesEpisodes episodes, WatchProgress p) {
  if (!episodes.savedOnly) return episodeAfter(episodes.list, p.videoId);
  final season = p.season;
  final number = p.episode;
  if (season == null || number == null) return null;
  // Its label, when it's still on the device: "7 & 8" is before 9
  final shown =
      episodes.list.where((e) => e.id == p.videoId).firstOrNull?.numbering ??
      EpisodeNumbering(number);
  return episodes.list
      .where((e) => e.comesRightAfter(season, shown))
      .firstOrNull;
}

/// Continue watching for Home and the Library (DESIGN.md §8): unfinished
/// movies and episodes resume; a finished episode offers the next one
/// ("Up next"). A series shows up once its episode list is in, and not at
/// all after its last episode. When the list can't be loaded, the next one
/// comes from the downloads, only if it's really the next
/// (docs/OFFLINE.md §4.7).
final continueEntriesProvider =
    Provider.autoDispose<AsyncValue<List<ContinueEntry>>>((ref) {
      final rows = ref.watch(continueWatchingProvider);
      return rows.whenData(
        (list) => [
          for (final p in list)
            if (!p.isFinished)
              ContinueEntry(p)
            else if (p.seriesId case final series?)
              if (_nextOf(ref.watch(seriesEpisodesProvider(series)), p)
                  case final next?)
                ContinueEntry(p, upNext: next),
        ],
      );
    });

/// [continueEntriesProvider] for the Offline Home (docs/OFFLINE.md §4.5):
/// the ones that play without Cinemana first.
final continueSavedFirstProvider =
    Provider.autoDispose<AsyncValue<List<ContinueEntry>>>((ref) {
      return ref.watch(continueEntriesProvider).whenData((entries) {
        final saved = <ContinueEntry>[];
        final others = <ContinueEntry>[];
        for (final e in entries) {
          (ref.watch(isDownloadedProvider(e.videoId)) ? saved : others).add(e);
        }
        return [...saved, ...others];
      });
    });

/// Refreshes the stored titles and posters of favorites and history from
/// `getVideosByIds`, once per session (PLAN.md §4.2 Library refresh). It
/// runs in the background: a failure keeps what is stored, and an offline
/// one tries again when Cinemana is back.
final libraryRefreshProvider = FutureProvider<void>((ref) async {
  final library = ref.read(libraryRepositoryProvider);
  try {
    final ids = await library.titleIds();
    if (ids.isEmpty) return;
    final fresh = await ref.orWhenBack(
      () => ref.read(mediaRepositoryProvider).byIds(ids),
    );
    if (fresh.isNotEmpty) await library.updateTitles(fresh);
  } on Object {
    // Offline or the API failed: the stored metadata stays.
  }
});
