import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/diagnostics/event_log.dart';
import '../../core/network/api_exception.dart';
import '../../data/models/media_item.dart';
import '../../data/models/series_check.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/media_repository.dart';
import '../details/details_providers.dart';
import '../player/player_controller.dart';
import 'library_providers.dart';

/// Looks for new episodes of the favorite series (docs/WATCHED.md §4): a
/// moment after Home opens, and when the app comes back.
class NewEpisodesChecker {
  NewEpisodesChecker(this._ref);

  final Ref _ref;
  bool _running = false;
  bool _disposed = false;

  /// After Home's own requests.
  static const startDelay = Duration(seconds: 5);

  /// How often one series is asked about.
  static const every = Duration(hours: 6);

  /// Series asked about in one run, the longest unchecked first.
  static const perRun = 30;
  static const _atOnce = 2;

  Future<void> run() async {
    if (_running || _disposed || PlayerController.openCount > 0) return;
    _running = true;
    var asked = 0, failed = 0, found = 0;
    try {
      final library = _ref.read(libraryRepositoryProvider);
      final media = _ref.read(mediaRepositoryProvider);
      final favorites = await library.watchFavorites().first;
      final checks = await library.watchSeriesChecks().first;
      final now = DateTime.now();
      DateTime? last(String id) => checks[id]?.checkedAt;
      bool isDue(String id) {
        final at = last(id);
        // A date in the future (the clock went back) counts as due.
        return at == null || at.isAfter(now) || now.difference(at) >= every;
      }

      final due =
          [
            for (final f in favorites)
              if (f.isSeries && isDue(f.id)) f.id,
          ]..sort((a, b) {
            final (x, y) = (last(a), last(b));
            if (x == null) return y == null ? 0 : -1;
            if (y == null) return 1;
            return x.compareTo(y);
          });
      final queue = due.take(perRun).iterator;
      var offline = false;
      Future<void> worker() async {
        while (!offline &&
            !_disposed &&
            PlayerController.openCount == 0 &&
            queue.moveNext()) {
          final id = queue.current;
          asked++;
          try {
            final episodes = await media.episodes(id);
            if (_disposed) return;
            if (await library.recordEpisodes(id, episodeKeys(episodes))) {
              found++;
              // Continue watching and Details hold the old list.
              if (!_disposed) _ref.invalidate(episodesProvider(id));
            }
          } on Object catch (e) {
            failed++; // What is stored stays; the next run asks again.
            if (e is ApiException && e.kind == ApiErrorKind.network) {
              offline = true;
            }
          }
        }
      }

      await Future.wait([for (var i = 0; i < _atOnce; i++) worker()]);
    } on Object catch (e) {
      logEvent('library', "can't check for new episodes: ${e.runtimeType}");
    } finally {
      _running = false;
      if (asked > 0) {
        logEvent(
          'library',
          'new episodes: asked $asked, found $found, failed $failed',
        );
      }
    }
  }
}

/// Home watches this, so the checks run while the app is in use.
final newEpisodesCheckerProvider = Provider<NewEpisodesChecker>((ref) {
  final checker = NewEpisodesChecker(ref);
  final start = Timer(NewEpisodesChecker.startDelay, checker.run);
  final lifecycle = AppLifecycleListener(onResume: checker.run);
  ref.onDispose(() {
    checker._disposed = true;
    start.cancel();
    lifecycle.dispose();
  });
  return checker;
});

/// Favorite series with episodes not seen yet: series ID → its check.
final newEpisodesProvider = Provider.autoDispose<Map<String, SeriesCheck>>((
  ref,
) {
  final checks = ref.watch(seriesChecksProvider).value ?? const {};
  return {
    for (final c in checks.values)
      if (c.fresh.isNotEmpty) c.seriesId: c,
  };
});

/// Home's New episodes row, the latest find first.
final newEpisodeSeriesProvider = Provider.autoDispose<List<MediaItem>>((ref) {
  final fresh = ref.watch(newEpisodesProvider);
  if (fresh.isEmpty) return const [];
  final favorites = ref.watch(favoritesProvider).value ?? const [];
  return [
    for (final f in favorites)
      if (fresh.containsKey(f.id)) f,
  ]..sort((a, b) {
    final x = fresh[a.id]!.foundAt, y = fresh[b.id]!.foundAt;
    return x == null || y == null ? 0 : y.compareTo(x);
  });
});

/// Continue watching on Home: without the series in the New episodes row
/// above it, so none shows twice. The Library keeps them all.
final homeContinueProvider = Provider.autoDispose<List<ContinueEntry>>((ref) {
  final entries = ref.watch(continueEntriesProvider).value ?? const [];
  final fresh = {for (final s in ref.watch(newEpisodeSeriesProvider)) s.id};
  return [
    for (final e in entries)
      if (!fresh.contains(e.progress.titleId)) e,
  ];
});

/// Details watches this: once its episode list is in, the series has
/// nothing new any more. Adding it to Favorites there counts as seen too, so
/// the next episode is already news.
final seenEpisodesProvider = Provider.autoDispose.family<void, String>((
  ref,
  seriesId,
) {
  final library = ref.read(libraryRepositoryProvider);
  void seen() {
    final episodes = ref.read(episodesProvider(seriesId)).value;
    if (episodes == null || episodes.isEmpty) return;
    unawaited(
      library
          .seenEpisodes(seriesId, episodeKeys(episodes))
          .catchError((Object _) {}),
    );
  }

  ref
    ..listen(episodesProvider(seriesId), (_, _) => seen())
    ..listen(isFavoriteProvider(seriesId), (_, next) {
      if (next.value ?? false) seen();
    });
  seen();
});

/// "S2 E5", or "3 new episodes"; null when [seriesId] has nothing new.
String? newEpisodesNote(
  AppLocalizations l10n,
  Map<String, SeriesCheck> fresh,
  String seriesId,
) {
  final keys = fresh[seriesId]?.fresh;
  if (keys == null || keys.isEmpty) return null;
  if (keys.length > 1) return l10n.newEpisodeCount(keys.length);
  final (season, episode) = keys.single;
  return l10n.seasonEpisodeShort(season, episode);
}
