import 'dart:async';
import 'dart:convert';
import 'dart:ui' show TextDirection;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/diagnostics/start_record.dart';
import '../../core/network/api_endpoints.dart' show VideoKind;
import '../../core/storage/database.dart';
import '../models/localized_text.dart';
import '../models/media_item.dart';
import '../models/playback_models.dart' show Episode;
import '../models/series_check.dart';
import '../models/subtitle_choice.dart';
import '../models/watch_progress.dart';

/// The Library: watch history (what was watched and how far, PLAYER.md
/// §7.6), titles hidden from Continue watching, favorites, and the subtitle
/// choices of each title (§7.2).
abstract interface class LibraryRepository {
  /// Saves or replaces the row for [progress.videoId].
  Future<void> save(WatchProgress progress);

  Future<WatchProgress?> progress(String videoId);

  /// Forgets how far [videoId] (a movie or an episode) was watched, as if it
  /// never was. [save] with the old row undoes it.
  Future<void> clearProgress(String videoId);

  Stream<WatchProgress?> watchProgress(String videoId);

  /// A series' episodes: episode ID → progress.
  Stream<Map<String, WatchProgress>> watchSeries(String seriesId);

  /// Continue watching: the newest row of each title, newest first (see
  /// [continueFrom]). A series whose newest episode is finished stays, so
  /// its next episode can be offered.
  Stream<List<WatchProgress>> watchContinue();

  /// Removes [titleId] (a movie or series) from Continue watching until it
  /// is watched again. Its history stays.
  Future<void> hideFromContinue(String titleId);

  /// Undoes [hideFromContinue].
  Future<void> showInContinue(String titleId);

  /// Marks the movie [item], or [episodes] of the series [item], as watched
  /// (docs/WATCHED.md §3, dated by [watchedMarks]). A title hidden from
  /// Continue watching stays hidden. The result undoes it ([restore]).
  Future<WatchedChange> markWatched(
    MediaItem item, {
    List<Episode> episodes = const [],
  });

  /// Forgets [videoIds] (a movie or episodes of [titleId]): their rows are
  /// deleted, because an unfinished row would still be the series' newest.
  Future<WatchedChange> markUnwatched(
    String titleId,
    Iterable<String> videoIds,
  );

  /// Puts back the rows [change] replaced or deleted.
  Future<void> restore(WatchedChange change);

  /// Favorites, the last added first.
  Stream<List<MediaItem>> watchFavorites();

  Stream<bool> watchIsFavorite(String titleId);

  /// Saves [item]'s movie or series (by [MediaItem.seriesId]), or moves it
  /// to the front.
  Future<void> addFavorite(MediaItem item);

  Future<void> removeFavorite(String titleId);

  /// New-episode checks of the favorite series (docs/WATCHED.md §4).
  Stream<Map<String, SeriesCheck>> watchSeriesChecks();

  /// Stores the API's answer for a favorite series ([SeriesCheck.after]).
  /// True when it had new episodes. Does nothing for other series.
  Future<bool> recordEpisodes(String seriesId, Set<EpisodeKey> fetched);

  /// The user saw the episode list [shown]: a favorite series has nothing
  /// new any more.
  Future<void> seenEpisodes(String seriesId, Set<EpisodeKey> shown);

  /// Every movie and series in the favorites or the history.
  Future<Set<String>> titleIds();

  /// Rewrites the stored titles, posters, years and genres with [fresh]
  /// metadata (from `getVideosByIds`). Missing fields keep their old value,
  /// each title language on its own. A genre is one English/Arabic pair: a
  /// fresh genre replaces the old pair whole, so two genres' names never
  /// mix.
  Future<void> updateTitles(Iterable<MediaItem> fresh);

  /// What was picked in the subtitle menu for [titleId] (a movie or series).
  Future<SubtitleChoice?> subtitleChoice(String titleId);

  Future<void> saveSubtitleChoice(String titleId, SubtitleChoice choice);

  /// The delays set for [videoId] (a movie or an episode), by track
  /// (`SubtitleOption.key`).
  Future<Map<String, Duration>> subtitleDelays(String videoId);

  /// Zero forgets it.
  Future<void> saveSubtitleDelay(String videoId, String track, Duration delay);
}

/// Continue watching from history [rows] (newest first): the newest row of
/// each movie or series, newest first. Finished movies drop out; a series
/// stays even when its newest episode is finished (its next episode is the
/// one to offer). A title in [hidden] is left out unless it was watched
/// after it was hidden.
List<WatchProgress> continueFrom(
  Iterable<WatchProgress> rows, {
  Map<String, DateTime> hidden = const {},
}) {
  bool shown(WatchProgress p) {
    final hiddenAt = hidden[p.titleId];
    return hiddenAt == null || hiddenAt.isBefore(p.updatedAt);
  }

  final seen = <String>{};
  return [
    for (final p in rows)
      if (seen.add(p.titleId) && (p.isSeries || !p.isFinished) && shown(p)) p,
  ];
}

/// What a mark changed, to undo it: each video's row before ([before], null
/// when it had none), and when the title was hidden from Continue watching.
class WatchedChange {
  const WatchedChange(this.titleId, this.before, {this.hiddenAt});

  final String titleId;
  final Map<String, WatchProgress?> before;
  final DateTime? hiddenAt;

  bool get isEmpty => before.isEmpty;
}

/// The rows that mark [item] (a movie), or [episodes] of the series [item],
/// as watched, given the title's rows in [existing].
///
/// Play and Continue watching follow a series' newest row, so the dates
/// decide where they go (docs/WATCHED.md §3). When the furthest marked
/// episode is at or past the newest row's, it becomes the newest, and the
/// episode after it is offered. Otherwise the marks are dated just before
/// the newest row, and nothing moves. They are a second apart in episode
/// order: the database keeps whole seconds.
List<WatchProgress> watchedMarks(
  MediaItem item, {
  required List<Episode> episodes,
  required Iterable<WatchProgress> existing,
  required DateTime now,
}) {
  const second = Duration(seconds: 1);
  final rows = {for (final p in existing) p.videoId: p};
  bool finished(String id) => rows[id]?.isFinished ?? false;
  WatchProgress row(String id, DateTime at, Duration? length, [Episode? e]) {
    final old = rows[id];
    final known = length ?? old?.duration ?? Duration.zero;
    return WatchProgress(
      videoId: id,
      seriesId: e == null ? null : item.seriesId,
      season: e?.season,
      episode: e?.episode,
      position: known,
      duration: known,
      finished: true,
      updatedAt: at,
      title: item.title,
      posterUrl: item.posterUrl ?? item.hdPosterUrl ?? old?.posterUrl,
      kind: e == null ? VideoKind.movies : VideoKind.series,
    );
  }

  if (!item.isSeries && episodes.isEmpty) {
    return finished(item.id) ? const [] : [row(item.id, now, item.duration)];
  }
  if (episodes.isEmpty) return const [];
  int order((int, int) a, (int, int) b) =>
      a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2);
  final sorted = [...episodes]
    ..sort((a, b) => order((a.season, a.episode), (b.season, b.episode)));
  final last = sorted.last;
  final newest = rows.values.fold<WatchProgress?>(
    null,
    (a, b) => a == null || b.updatedAt.isAfter(a.updatedAt) ? b : a,
  );
  final forward =
      newest == null ||
      newest.videoId == last.id ||
      order(
            (last.season, last.episode),
            (newest.season ?? 0, newest.episode ?? 0),
          ) >=
          0;
  final marked = [
    for (final e in sorted)
      if (!finished(e.id) ||
          (forward && e.id == last.id && newest?.videoId != last.id))
        e,
  ];
  // Past the newest row even when the clock went back.
  final end = !forward
      ? newest.updatedAt.subtract(second)
      : newest == null || newest.updatedAt.add(second).isBefore(now)
      ? now
      : newest.updatedAt.add(second);
  // When the furthest episode is the newest row and already finished, it
  // keeps its date: the others go before it.
  final top = forward && marked.isNotEmpty && marked.last.id != last.id
      ? newest!.updatedAt.subtract(second)
      : end;
  return [
    for (final (i, e) in marked.indexed)
      row(e.id, top.subtract(second * (marked.length - 1 - i)), e.duration, e),
  ];
}

/// When a title hidden at [hiddenAt] must count as hidden so that [marks]
/// don't bring it back; null when it isn't hidden now.
DateTime? _stillHidden(
  DateTime? hiddenAt,
  Iterable<WatchProgress> existing,
  Iterable<WatchProgress> marks,
) {
  if (hiddenAt == null || existing.any((p) => hiddenAt.isBefore(p.updatedAt))) {
    return null;
  }
  return marks.fold<DateTime>(
    hiddenAt,
    (at, p) => p.updatedAt.isAfter(at) ? p.updatedAt : at,
  );
}

/// The favorite form of [item]: its movie or series, with what a poster
/// card shows.
MediaItem favoriteOf(MediaItem item) => MediaItem(
  id: item.seriesId,
  title: item.title,
  posterUrl: item.posterUrl ?? item.hdPosterUrl,
  year: item.year,
  kind: item.kind ?? (item.rootSeriesId != null ? VideoKind.series : null),
  categories: item.categories.take(1).toList(),
);

class DriftLibraryRepository implements LibraryRepository {
  DriftLibraryRepository(this._db);

  final AppDatabase _db;

  static WatchProgress _fromRow(WatchHistoryData r) => WatchProgress(
    videoId: r.videoId,
    seriesId: r.seriesId,
    season: r.season,
    episode: r.episode,
    position: Duration(milliseconds: r.positionMs),
    duration: Duration(milliseconds: r.durationMs),
    finished: r.finished,
    updatedAt: r.updatedAt,
    title: LocalizedText(en: r.titleEn, ar: r.titleAr),
    posterUrl: r.posterUrl,
    kind: VideoKind.values.asNameMap()[r.kind],
  );

  @override
  Future<void> save(WatchProgress p) => _db
      .into(_db.watchHistory)
      .insertOnConflictUpdate(
        WatchHistoryCompanion.insert(
          videoId: p.videoId,
          seriesId: Value(p.seriesId),
          season: Value(p.season),
          episode: Value(p.episode),
          positionMs: p.position.inMilliseconds,
          durationMs: p.duration.inMilliseconds,
          finished: p.isFinished,
          updatedAt: p.updatedAt,
          titleEn: Value(p.title.en),
          titleAr: Value(p.title.ar),
          posterUrl: Value(p.posterUrl),
          kind: Value(p.kind?.name),
        ),
      );

  SimpleSelectStatement<$WatchHistoryTable, WatchHistoryData> _byId(
    String id,
  ) => _db.select(_db.watchHistory)..where((t) => t.videoId.equals(id));

  @override
  Future<WatchProgress?> progress(String videoId) async {
    final row = await _byId(videoId).getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<void> clearProgress(String videoId) => (_db.delete(
    _db.watchHistory,
  )..where((t) => t.videoId.equals(videoId))).go();

  @override
  Stream<WatchProgress?> watchProgress(String videoId) =>
      _byId(videoId)
          .watchSingleOrNull()
          .map((r) => r == null ? null : _fromRow(r));

  @override
  Stream<Map<String, WatchProgress>> watchSeries(String seriesId) =>
      (_db.select(_db.watchHistory)..where((t) => t.seriesId.equals(seriesId)))
          .watch()
          .map((rows) => {for (final r in rows) r.videoId: _fromRow(r)});

  @override
  Stream<List<WatchProgress>> watchContinue() {
    final h = _db.watchHistory;
    final hidden = _db.continueHidden;
    final query = _db.select(h).join([
      leftOuterJoin(
        hidden,
        hidden.titleId.equalsExp(coalesce([h.seriesId, h.videoId])),
      ),
    ])..orderBy([OrderingTerm.desc(h.updatedAt)]);
    return query.watch().map((rows) {
      final hiddenAt = <String, DateTime>{};
      final progress = <WatchProgress>[];
      for (final r in rows) {
        final p = _fromRow(r.readTable(h));
        progress.add(p);
        if (r.readTableOrNull(hidden) case final x?) {
          hiddenAt[x.titleId] = x.hiddenAt;
        }
      }
      return continueFrom(progress, hidden: hiddenAt);
    });
  }

  @override
  Future<void> hideFromContinue(String titleId) async {
    // Hidden up to now, or up to the newest row if the clock went back, so
    // only a later watch brings the title back.
    final newest =
        await (_db.select(_db.watchHistory)
              ..where(
                (t) => t.seriesId.equals(titleId) | t.videoId.equals(titleId),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
              ..limit(1))
            .getSingleOrNull();
    final now = DateTime.now();
    final at = newest == null || newest.updatedAt.isBefore(now)
        ? now
        : newest.updatedAt;
    await _db
        .into(_db.continueHidden)
        .insertOnConflictUpdate(
          ContinueHiddenCompanion.insert(titleId: titleId, hiddenAt: at),
        );
  }

  @override
  Future<void> showInContinue(String titleId) => (_db.delete(
    _db.continueHidden,
  )..where((t) => t.titleId.equals(titleId))).go();

  Future<List<WatchProgress>> _titleRows(String titleId) async => [
    for (final r
        in await (_db.select(_db.watchHistory)..where(
              (t) => t.seriesId.equals(titleId) | t.videoId.equals(titleId),
            ))
            .get())
      _fromRow(r),
  ];

  Future<DateTime?> _hiddenAt(String titleId) async => (await (_db.select(
    _db.continueHidden,
  )..where((t) => t.titleId.equals(titleId))).getSingleOrNull())?.hiddenAt;

  Future<void> _setHidden(String titleId, DateTime at) => _db
      .into(_db.continueHidden)
      .insertOnConflictUpdate(
        ContinueHiddenCompanion.insert(titleId: titleId, hiddenAt: at),
      );

  @override
  Future<WatchedChange> markWatched(
    MediaItem item, {
    List<Episode> episodes = const [],
  }) => _db.transaction(() async {
    final titleId = item.seriesId;
    final existing = await _titleRows(titleId);
    final marks = watchedMarks(
      item,
      episodes: episodes,
      existing: existing,
      now: DateTime.now(),
    );
    final hiddenAt = await _hiddenAt(titleId);
    final hidden = _stillHidden(hiddenAt, existing, marks);
    if (hidden != null) await _setHidden(titleId, hidden);
    for (final p in marks) {
      await save(p);
    }
    final old = {for (final p in existing) p.videoId: p};
    return WatchedChange(titleId, {
      for (final p in marks) p.videoId: old[p.videoId],
    }, hiddenAt: hiddenAt);
  });

  @override
  Future<WatchedChange> markUnwatched(
    String titleId,
    Iterable<String> videoIds,
  ) => _db.transaction(() async {
    final ids = videoIds.toSet();
    final gone = [
      for (final p in await _titleRows(titleId))
        if (ids.contains(p.videoId)) p,
    ];
    for (final p in gone) {
      await _delete(p.videoId);
    }
    return WatchedChange(titleId, {
      for (final p in gone) p.videoId: p,
    }, hiddenAt: await _hiddenAt(titleId));
  });

  Future<void> _delete(String videoId) => (_db.delete(
    _db.watchHistory,
  )..where((t) => t.videoId.equals(videoId))).go();

  @override
  Future<void> restore(WatchedChange change) => _db.transaction(() async {
    for (final MapEntry(key: id, value: row) in change.before.entries) {
      row == null ? await _delete(id) : await save(row);
    }
    if (change.hiddenAt case final at?) await _setHidden(change.titleId, at);
  });

  static MediaItem _favoriteFromRow(FavoriteRow r) => MediaItem(
    id: r.titleId,
    title: LocalizedText(en: r.titleEn, ar: r.titleAr),
    posterUrl: r.posterUrl,
    year: r.year,
    kind: VideoKind.values.asNameMap()[r.kind],
    categories: [
      if (r.genreEn != null || r.genreAr != null)
        LocalizedText(en: r.genreEn, ar: r.genreAr),
    ],
  );

  @override
  Stream<List<MediaItem>> watchFavorites() =>
      (_db.select(_db.favorites)..orderBy([
            (t) => OrderingTerm.desc(t.addedAt),
            // Same second: the later insert first.
            (_) => OrderingTerm.desc(const CustomExpression<int>('rowid')),
          ]))
          .watch()
          .map((rows) => [for (final r in rows) _favoriteFromRow(r)]);

  @override
  Stream<bool> watchIsFavorite(String titleId) =>
      (_db.select(_db.favorites)..where((t) => t.titleId.equals(titleId)))
          .watchSingleOrNull()
          .map((r) => r != null);

  @override
  Future<void> addFavorite(MediaItem item) async {
    final f = favoriteOf(item);
    final genre = f.categories.firstOrNull;
    // Delete first, so a re-added title gets a new rowid (the tie-break).
    await _db.transaction(() async {
      await _deleteFavorite(f.id);
      await _db
          .into(_db.favorites)
          .insert(
            FavoritesCompanion.insert(
              titleId: f.id,
              titleEn: Value(f.title.en),
              titleAr: Value(f.title.ar),
              posterUrl: Value(f.posterUrl),
              kind: Value(f.kind?.name),
              year: Value(f.year),
              genreEn: Value(genre?.en),
              genreAr: Value(genre?.ar),
              addedAt: DateTime.now(),
            ),
          );
    });
  }

  Future<void> _deleteFavorite(String titleId) =>
      (_db.delete(_db.favorites)..where((t) => t.titleId.equals(titleId))).go();

  @override
  Future<void> removeFavorite(String titleId) => _db.transaction(() async {
    await _deleteFavorite(titleId);
    await (_db.delete(
      _db.seriesChecks,
    )..where((t) => t.seriesId.equals(titleId))).go();
  });

  static SeriesCheck _checkFromRow(SeriesCheckRow r) => SeriesCheck(
    seriesId: r.seriesId,
    known: _keys(r.known),
    fresh: _keys(r.fresh),
    checkedAt: r.checkedAt,
    foundAt: r.foundAt,
  );

  static Set<EpisodeKey> _keys(String json) => {
    for (final k in jsonDecode(json) as List)
      if (k case [final int season, final int episode]) (season, episode),
  };

  static String _json(Set<EpisodeKey> keys) => jsonEncode([
    for (final (season, episode) in keys) [season, episode],
  ]);

  @override
  Stream<Map<String, SeriesCheck>> watchSeriesChecks() => _db
      .select(_db.seriesChecks)
      .watch()
      .map((rows) => {for (final r in rows) r.seriesId: _checkFromRow(r)});

  /// Replaces the check of [seriesId] when it is a favorite.
  Future<(SeriesCheck?, SeriesCheck)?> _updateCheck(
    String seriesId,
    SeriesCheck Function(SeriesCheck? old) update,
  ) => _db.transaction(() async {
    final favorite = await (_db.select(
      _db.favorites,
    )..where((t) => t.titleId.equals(seriesId))).getSingleOrNull();
    if (favorite == null) return null;
    final row = await (_db.select(
      _db.seriesChecks,
    )..where((t) => t.seriesId.equals(seriesId))).getSingleOrNull();
    final old = row == null ? null : _checkFromRow(row);
    final c = update(old);
    await _db
        .into(_db.seriesChecks)
        .insertOnConflictUpdate(
          SeriesChecksCompanion.insert(
            seriesId: seriesId,
            known: _json(c.known),
            fresh: _json(c.fresh),
            checkedAt: c.checkedAt,
            foundAt: Value(c.foundAt),
          ),
        );
    return (old, c);
  });

  @override
  Future<bool> recordEpisodes(String seriesId, Set<EpisodeKey> fetched) async {
    final now = DateTime.now();
    final change = await _updateCheck(
      seriesId,
      (old) => SeriesCheck.after(old, seriesId, fetched, now),
    );
    return _foundMore(change);
  }

  @override
  Future<void> seenEpisodes(String seriesId, Set<EpisodeKey> shown) async {
    final now = DateTime.now();
    await _updateCheck(
      seriesId,
      (old) => SeriesCheck.seen(old, seriesId, shown, now),
    );
  }

  @override
  Future<Set<String>> titleIds() async {
    final favorites = await _db.select(_db.favorites).get();
    final history = await _db.select(_db.watchHistory).get();
    return {
      for (final f in favorites) f.titleId,
      for (final h in history) h.seriesId ?? h.videoId,
    };
  }

  @override
  Future<void> updateTitles(Iterable<MediaItem> fresh) =>
      _db.transaction(() async {
        for (final item in fresh) {
          final id = item.seriesId;
          Value<T> keep<T>(T? v) => v == null ? const Value.absent() : Value(v);
          final genre = item.categories.firstOrNull;
          final poster = item.posterUrl ?? item.hdPosterUrl;
          await (_db.update(
            _db.favorites,
          )..where((t) => t.titleId.equals(id))).write(
            FavoritesCompanion(
              titleEn: keep(item.title.en),
              titleAr: keep(item.title.ar),
              posterUrl: keep(poster),
              year: keep(item.year),
              genreEn: genre == null ? const Value.absent() : Value(genre.en),
              genreAr: genre == null ? const Value.absent() : Value(genre.ar),
            ),
          );
          await (_db.update(_db.watchHistory)..where(
                (t) =>
                    t.seriesId.equals(id) |
                    (t.seriesId.isNull() & t.videoId.equals(id)),
              ))
              .write(
                WatchHistoryCompanion(
                  titleEn: keep(item.title.en),
                  titleAr: keep(item.title.ar),
                  posterUrl: keep(poster),
                ),
              );
        }
      });

  @override
  Future<SubtitleChoice?> subtitleChoice(String titleId) async {
    final row = await (_db.select(
      _db.subtitleChoices,
    )..where((t) => t.titleId.equals(titleId))).getSingleOrNull();
    return row == null
        ? null
        : SubtitleChoice(
            track: row.track,
            directions: _directions(row.directions),
          );
  }

  /// Bad JSON or an unknown direction is no direction.
  static Map<String, TextDirection> _directions(String json) {
    try {
      final byName = TextDirection.values.asNameMap();
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(json) as Map<String, dynamic>).entries)
          key: ?byName[value],
      };
    } on Object {
      return const {};
    }
  }

  @override
  Future<void> saveSubtitleChoice(String titleId, SubtitleChoice choice) => _db
      .into(_db.subtitleChoices)
      .insertOnConflictUpdate(
        SubtitleChoicesCompanion.insert(
          titleId: titleId,
          track: Value(choice.track),
          directions: Value(
            jsonEncode({
              for (final e in choice.directions.entries) e.key: e.value.name,
            }),
          ),
        ),
      );

  @override
  Future<Map<String, Duration>> subtitleDelays(String videoId) async {
    final rows = await (_db.select(
      _db.subtitleDelays,
    )..where((t) => t.videoId.equals(videoId))).get();
    return {for (final r in rows) r.track: Duration(milliseconds: r.delayMs)};
  }

  @override
  Future<void> saveSubtitleDelay(
    String videoId,
    String track,
    Duration delay,
  ) async {
    if (delay == Duration.zero) {
      await (_db.delete(
        _db.subtitleDelays,
      )..where((t) => t.videoId.equals(videoId) & t.track.equals(track))).go();
      return;
    }
    await _db
        .into(_db.subtitleDelays)
        .insertOnConflictUpdate(
          SubtitleDelaysCompanion.insert(
            videoId: videoId,
            track: track,
            delayMs: delay.inMilliseconds,
          ),
        );
  }
}

bool _foundMore((SeriesCheck?, SeriesCheck)? change) =>
    change != null && change.$2.fresh.length > (change.$1?.fresh.length ?? 0);

/// The database, opened once. Tests replace [libraryRepositoryProvider]
/// instead.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  StartRecord.instance.step(StartStep.database);
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => DriftLibraryRepository(ref.watch(appDatabaseProvider)),
);

final watchProgressProvider = StreamProvider.autoDispose
    .family<WatchProgress?, String>(
      (ref, videoId) =>
          ref.watch(libraryRepositoryProvider).watchProgress(videoId),
    );

final seriesProgressProvider = StreamProvider.autoDispose
    .family<Map<String, WatchProgress>, String>(
      (ref, seriesId) =>
          ref.watch(libraryRepositoryProvider).watchSeries(seriesId),
    );

final continueWatchingProvider =
    StreamProvider.autoDispose<List<WatchProgress>>(
      (ref) => ref.watch(libraryRepositoryProvider).watchContinue(),
    );

final favoritesProvider = StreamProvider.autoDispose<List<MediaItem>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchFavorites(),
);

final isFavoriteProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, titleId) =>
      ref.watch(libraryRepositoryProvider).watchIsFavorite(titleId),
);

final seriesChecksProvider =
    StreamProvider.autoDispose<Map<String, SeriesCheck>>(
      (ref) => ref.watch(libraryRepositoryProvider).watchSeriesChecks(),
    );

/// In-memory [LibraryRepository] for tests. Streams emit the current value
/// on listen and after every save.
class MemoryLibraryRepository implements LibraryRepository {
  MemoryLibraryRepository([
    Iterable<WatchProgress> rows = const [],
    Iterable<MediaItem> favorites = const [],
  ]) : rows = {for (final r in rows) r.videoId: r},
       favorites = {for (final f in favorites.map(favoriteOf)) f.id: f};

  final Map<String, WatchProgress> rows;

  /// Oldest added first.
  final Map<String, MediaItem> favorites;
  final Map<String, DateTime> hidden = {};
  final _changes = StreamController<void>.broadcast();

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  List<WatchProgress> get _newestFirst =>
      rows.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<void> save(WatchProgress progress) async {
    rows[progress.videoId] = progress;
    _changes.add(null);
  }

  @override
  Future<WatchProgress?> progress(String videoId) async => rows[videoId];

  @override
  Future<void> clearProgress(String videoId) async {
    rows.remove(videoId);
    _changes.add(null);
  }

  @override
  Stream<WatchProgress?> watchProgress(String videoId) =>
      _watch(() => rows[videoId]);

  @override
  Stream<Map<String, WatchProgress>> watchSeries(String seriesId) => _watch(
    () => {
      for (final p in rows.values)
        if (p.seriesId == seriesId) p.videoId: p,
    },
  );

  @override
  Stream<List<WatchProgress>> watchContinue() =>
      _watch(() => continueFrom(_newestFirst, hidden: hidden));

  @override
  Future<void> hideFromContinue(String titleId) async {
    final newest = _newestFirst
        .where((p) => p.titleId == titleId)
        .firstOrNull
        ?.updatedAt;
    final now = DateTime.now();
    hidden[titleId] = newest != null && newest.isAfter(now) ? newest : now;
    _changes.add(null);
  }

  List<WatchProgress> _titleRows(String titleId) => [
    for (final p in rows.values)
      if (p.titleId == titleId || p.videoId == titleId) p,
  ];

  @override
  Future<WatchedChange> markWatched(
    MediaItem item, {
    List<Episode> episodes = const [],
  }) async {
    final titleId = item.seriesId;
    final existing = _titleRows(titleId);
    final now = DateTime.now();
    final marks = watchedMarks(
      item,
      episodes: episodes,
      existing: existing,
      now: now,
    );
    final hiddenAt = hidden[titleId];
    final still = _stillHidden(hiddenAt, existing, marks);
    if (still != null) hidden[titleId] = still;
    final before = {for (final p in marks) p.videoId: rows[p.videoId]};
    for (final p in marks) {
      rows[p.videoId] = p;
    }
    _changes.add(null);
    return WatchedChange(titleId, before, hiddenAt: hiddenAt);
  }

  @override
  Future<WatchedChange> markUnwatched(
    String titleId,
    Iterable<String> videoIds,
  ) async {
    final ids = videoIds.toSet();
    final before = {
      for (final p in _titleRows(titleId))
        if (ids.contains(p.videoId)) p.videoId: p,
    };
    rows.removeWhere((id, _) => before.containsKey(id));
    _changes.add(null);
    return WatchedChange(titleId, before, hiddenAt: hidden[titleId]);
  }

  @override
  Future<void> restore(WatchedChange change) async {
    for (final MapEntry(key: id, value: row) in change.before.entries) {
      row == null ? rows.remove(id) : rows[id] = row;
    }
    if (change.hiddenAt case final at?) hidden[change.titleId] = at;
    _changes.add(null);
  }

  @override
  Future<void> showInContinue(String titleId) async {
    hidden.remove(titleId);
    _changes.add(null);
  }

  @override
  Stream<List<MediaItem>> watchFavorites() =>
      _watch(() => favorites.values.toList().reversed.toList());

  @override
  Stream<bool> watchIsFavorite(String titleId) =>
      _watch(() => favorites.containsKey(titleId));

  @override
  Future<void> addFavorite(MediaItem item) async {
    final f = favoriteOf(item);
    favorites
      ..remove(f.id)
      ..[f.id] = f;
    _changes.add(null);
  }

  @override
  Future<void> removeFavorite(String titleId) async {
    favorites.remove(titleId);
    checks.remove(titleId);
    _changes.add(null);
  }

  final Map<String, SeriesCheck> checks = {};

  @override
  Stream<Map<String, SeriesCheck>> watchSeriesChecks() =>
      _watch(() => Map.of(checks));

  @override
  Future<bool> recordEpisodes(String seriesId, Set<EpisodeKey> fetched) async {
    if (!favorites.containsKey(seriesId)) return false;
    final old = checks[seriesId];
    final c = SeriesCheck.after(old, seriesId, fetched, DateTime.now());
    checks[seriesId] = c;
    _changes.add(null);
    return _foundMore((old, c));
  }

  @override
  Future<void> seenEpisodes(String seriesId, Set<EpisodeKey> shown) async {
    if (!favorites.containsKey(seriesId)) return;
    checks[seriesId] = SeriesCheck.seen(
      checks[seriesId],
      seriesId,
      shown,
      DateTime.now(),
    );
    _changes.add(null);
  }

  @override
  Future<Set<String>> titleIds() async => {
    ...favorites.keys,
    for (final p in rows.values) p.titleId,
  };

  /// What [updateTitles] was given, for tests.
  final updated = <MediaItem>[];

  @override
  Future<void> updateTitles(Iterable<MediaItem> fresh) async {
    updated.addAll(fresh);
    for (final item in fresh) {
      for (final p in rows.values.toList()) {
        if (p.titleId != item.seriesId) continue;
        rows[p.videoId] = WatchProgress(
          videoId: p.videoId,
          seriesId: p.seriesId,
          season: p.season,
          episode: p.episode,
          position: p.position,
          duration: p.duration,
          updatedAt: p.updatedAt,
          title: _merge(p.title, item.title),
          posterUrl: item.posterUrl ?? item.hdPosterUrl ?? p.posterUrl,
          kind: p.kind,
          finished: p.finished,
        );
      }
      final old = favorites[item.seriesId];
      if (old != null) {
        favorites[old.id] = MediaItem(
          id: old.id,
          title: _merge(old.title, item.title),
          posterUrl: item.posterUrl ?? item.hdPosterUrl ?? old.posterUrl,
          year: item.year ?? old.year,
          kind: old.kind,
          categories: item.categories.isEmpty
              ? old.categories
              : item.categories.take(1).toList(),
        );
      }
    }
    _changes.add(null);
  }

  final Map<String, SubtitleChoice> choices = {};

  /// Video ID → track → delay.
  final Map<String, Map<String, Duration>> delays = {};

  @override
  Future<SubtitleChoice?> subtitleChoice(String titleId) async =>
      choices[titleId];

  @override
  Future<void> saveSubtitleChoice(
    String titleId,
    SubtitleChoice choice,
  ) async => choices[titleId] = choice;

  @override
  Future<Map<String, Duration>> subtitleDelays(String videoId) async => {
    ...?delays[videoId],
  };

  @override
  Future<void> saveSubtitleDelay(
    String videoId,
    String track,
    Duration delay,
  ) async {
    final of = delays[videoId] ??= {};
    delay == Duration.zero ? of.remove(track) : of[track] = delay;
  }
}

/// [fresh] over [old], one language at a time (as the database does).
LocalizedText _merge(LocalizedText old, LocalizedText fresh) =>
    LocalizedText(en: fresh.en ?? old.en, ar: fresh.ar ?? old.ar);
