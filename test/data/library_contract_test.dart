// One contract for both LibraryRepository implementations: the real one
// (drift, on an in-memory SQLite) and the in-memory one every widget test
// uses. If they ever behave differently, the widget tests stop telling the
// truth about the app.

import 'dart:ui' show TextDirection;

import 'package:cinemakom/core/network/api_endpoints.dart' show VideoKind;
import 'package:cinemakom/core/storage/database.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/series_check.dart';
import 'package:cinemakom/data/models/subtitle_choice.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/features/details/play_target.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _min = Duration(minutes: 1);

/// Whole seconds: the database keeps no milliseconds.
final _t0 = DateTime.utc(2026, 11, 20, 12);
DateTime _at(int minutes) => _t0.add(Duration(minutes: minutes));

WatchProgress _movie(
  String id, {
  int minute = 0,
  Duration position = const Duration(minutes: 10),
  Duration duration = const Duration(minutes: 100),
  String title = 'Movie',
  bool? finished,
}) => WatchProgress(
  videoId: id,
  position: position,
  duration: duration,
  updatedAt: _at(minute),
  title: LocalizedText(en: title),
  kind: VideoKind.movies,
  finished: finished,
);

WatchProgress _episode(
  String id,
  String seriesId, {
  required int season,
  required int episode,
  int minute = 0,
  Duration position = const Duration(minutes: 5),
  Duration duration = const Duration(minutes: 22),
}) => WatchProgress(
  videoId: id,
  seriesId: seriesId,
  season: season,
  episode: episode,
  position: position,
  duration: duration,
  updatedAt: _at(minute),
  title: const LocalizedText(en: 'Series', ar: 'مسلسل'),
  posterUrl: 'https://img/series.jpg',
  kind: VideoKind.series,
);

void _contract(String name, LibraryRepository Function() make) {
  group(name, () {
    late LibraryRepository repo;
    setUp(() => repo = make());

    test('a subtitle choice is kept by title, the last one', () async {
      expect(await repo.subtitleChoice('s1'), isNull);
      await repo.saveSubtitleChoice('s1', const SubtitleChoice(track: 'en'));
      await repo.saveSubtitleChoice(
        's1',
        const SubtitleChoice(directions: {'ar': TextDirection.ltr}),
      );
      final choice = (await repo.subtitleChoice('s1'))!;
      expect(choice.track, isNull);
      expect(choice.directions, {'ar': TextDirection.ltr});
      expect(await repo.subtitleChoice('s2'), isNull);
    });

    test('a subtitle delay is kept by video and track; 0 forgets it', () async {
      const late = Duration(milliseconds: 1500);
      expect(await repo.subtitleDelays('e1'), isEmpty);
      await repo.saveSubtitleDelay('e1', 'ar', late);
      await repo.saveSubtitleDelay('e1', 'en', -late);
      await repo.saveSubtitleDelay('e2', 'ar', _min);
      await repo.saveSubtitleDelay('e1', 'ar', late * 2);
      expect(await repo.subtitleDelays('e1'), {'ar': late * 2, 'en': -late});
      await repo.saveSubtitleDelay('e1', 'ar', Duration.zero);
      expect(await repo.subtitleDelays('e1'), {'en': -late});
      expect(await repo.subtitleDelays('e2'), {'ar': _min});
    });

    test('a saved row reads back field for field', () async {
      final e = _episode('e3', 's1', season: 2, episode: 3, minute: 7);
      await repo.save(e);
      final back = (await repo.progress('e3'))!;
      expect(back.videoId, 'e3');
      expect(back.seriesId, 's1');
      expect((back.season, back.episode), (2, 3));
      expect(back.position, e.position);
      expect(back.duration, e.duration);
      expect(back.updatedAt.isAtSameMomentAs(e.updatedAt), isTrue);
      expect(back.title, e.title);
      expect(back.posterUrl, e.posterUrl);
      expect(back.kind, VideoKind.series);
      expect(back.isFinished, isFalse);
      expect(await repo.progress('nope'), isNull);
    });

    test('saving the same video again replaces its row', () async {
      await repo.save(_movie('m', position: _min));
      await repo.save(_movie('m', position: _min * 40, minute: 1));
      expect((await repo.progress('m'))!.position, _min * 40);
      expect((await repo.watchContinue().first).length, 1);
    });

    test('"finished" is kept as it was saved', () async {
      // Near the end: finished by the rule.
      await repo.save(_movie('a', position: _min * 99));
      // Stored explicitly, against the rule.
      await repo.save(_movie('b', position: _min * 99, finished: false));
      expect((await repo.progress('a'))!.isFinished, isTrue);
      expect((await repo.progress('b'))!.isFinished, isFalse);
    });

    test('watchProgress follows one video', () async {
      expect(await repo.watchProgress('m').first, isNull);
      await repo.save(_movie('m'));
      expect((await repo.watchProgress('m').first)!.videoId, 'm');
    });

    test('clearProgress forgets one video only, and saving it again undoes '
        'it', () async {
      await repo.save(_episode('e1', 's1', season: 1, episode: 1, minute: 1));
      await repo.save(_episode('e2', 's1', season: 1, episode: 2, minute: 2));
      final old = (await repo.progress('e2'))!;
      await repo.clearProgress('e2');
      expect(await repo.progress('e2'), isNull);
      expect((await repo.watchSeries('s1').first).keys, ['e1']);
      // Continue watching goes back to the episode watched before it.
      expect((await repo.watchContinue().first).single.videoId, 'e1');
      await repo.save(old);
      expect((await repo.watchContinue().first).single.videoId, 'e2');
      await repo.clearProgress('never watched');
    });

    test('watchSeries has that series\' episodes only', () async {
      await repo.save(_episode('e1', 's1', season: 1, episode: 1));
      await repo.save(_episode('e2', 's1', season: 1, episode: 2));
      await repo.save(_episode('x1', 's2', season: 1, episode: 1));
      await repo.save(_movie('m'));
      expect((await repo.watchSeries('s1').first).keys.toSet(), {'e1', 'e2'});
      expect(await repo.watchSeries('none').first, isEmpty);
    });

    group('Continue watching', () {
      test('the newest row of each title, newest first', () async {
        await repo.save(_episode('e1', 's1', season: 1, episode: 1, minute: 1));
        await repo.save(_movie('m', minute: 2));
        await repo.save(_episode('e2', 's1', season: 1, episode: 2, minute: 3));
        final rows = await repo.watchContinue().first;
        expect(rows.map((r) => r.videoId), ['e2', 'm']);
      });

      test('a finished movie leaves; a finished episode stays (its next '
          'one is offered)', () async {
        await repo.save(_movie('done', position: _min * 99, minute: 1));
        await repo.save(
          _episode(
            'e1',
            's1',
            season: 1,
            episode: 1,
            minute: 2,
            position: _min * 22,
          ),
        );
        final rows = await repo.watchContinue().first;
        expect(rows.map((r) => r.videoId), ['e1']);
        expect(rows.single.isFinished, isTrue);
      });

      test('an older unfinished episode doesn\'t bring back a series whose '
          'newest episode is the one shown', () async {
        await repo.save(_episode('e1', 's1', season: 1, episode: 1, minute: 5));
        await repo.save(_episode('e9', 's1', season: 1, episode: 9, minute: 1));
        final rows = await repo.watchContinue().first;
        expect(rows.map((r) => r.videoId), ['e1']);
      });

      test('a hidden title stays hidden until it is watched again', () async {
        await repo.save(_episode('e1', 's1', season: 1, episode: 1, minute: 1));
        await repo.save(_movie('m', minute: 2));
        await repo.hideFromContinue('s1');
        expect((await repo.watchContinue().first).map((r) => r.videoId), ['m']);
        // History stays.
        expect(await repo.progress('e1'), isNotNull);
        expect((await repo.watchSeries('s1').first).length, 1);

        // Undo brings it back as it was; hiding it again works.
        await repo.showInContinue('s1');
        expect((await repo.watchContinue().first).map((r) => r.videoId), [
          'm',
          'e1',
        ]);
        await repo.hideFromContinue('s1');

        // Watching another episode later brings the series back.
        final later = DateTime.now().toUtc().add(const Duration(hours: 1));
        await repo.save(
          WatchProgress(
            videoId: 'e2',
            seriesId: 's1',
            season: 1,
            episode: 2,
            position: _min,
            duration: _min * 22,
            updatedAt: DateTime.utc(
              later.year,
              later.month,
              later.day,
              later.hour,
              later.minute,
              later.second,
            ),
            title: const LocalizedText(en: 'Series'),
            kind: VideoKind.series,
          ),
        );
        expect((await repo.watchContinue().first).first.videoId, 'e2');
      });

      test('hiding while the clock is behind the newest row still hides it '
          'until a later watch', () async {
        final future = DateTime.now().toUtc().add(const Duration(days: 2));
        DateTime whole(DateTime d) =>
            DateTime.utc(d.year, d.month, d.day, d.hour, d.minute, d.second);
        await repo.save(
          WatchProgress(
            videoId: 'm',
            position: _min * 10,
            duration: _min * 100,
            updatedAt: whole(future),
            title: const LocalizedText(en: 'Movie'),
          ),
        );
        await repo.hideFromContinue('m');
        expect(await repo.watchContinue().first, isEmpty);
        await repo.save(
          WatchProgress(
            videoId: 'm',
            position: _min * 11,
            duration: _min * 100,
            updatedAt: whole(future.add(const Duration(minutes: 1))),
            title: const LocalizedText(en: 'Movie'),
          ),
        );
        expect((await repo.watchContinue().first).single.videoId, 'm');
      });

      test('hiding a title with no history is harmless', () async {
        await repo.hideFromContinue('ghost');
        await repo.save(_movie('m'));
        expect((await repo.watchContinue().first).single.videoId, 'm');
      });
    });

    group('favorites', () {
      test('an episode is saved as its series, with one genre', () async {
        await repo.addFavorite(
          const MediaItem(
            id: 'e5',
            rootSeriesId: 's1',
            title: LocalizedText(en: 'Series'),
            hdPosterUrl: 'https://img/hd.jpg',
            year: 1994,
            categories: [
              LocalizedText(en: 'Comedy', ar: 'كوميدي'),
              LocalizedText(en: 'Romance'),
            ],
          ),
        );
        final f = (await repo.watchFavorites().first).single;
        expect(f.id, 's1');
        expect(f.kind, VideoKind.series);
        expect(f.posterUrl, 'https://img/hd.jpg');
        expect(f.year, 1994);
        expect(f.categories, [const LocalizedText(en: 'Comedy', ar: 'كوميدي')]);
        expect(await repo.watchIsFavorite('s1').first, isTrue);
        expect(await repo.watchIsFavorite('e5').first, isFalse);
      });

      test(
        'the last added first; adding again moves it to the front',
        () async {
          for (final id in ['a', 'b', 'c']) {
            await repo.addFavorite(MediaItem(id: id));
          }
          expect((await repo.watchFavorites().first).map((f) => f.id), [
            'c',
            'b',
            'a',
          ]);
          await repo.addFavorite(const MediaItem(id: 'a'));
          expect((await repo.watchFavorites().first).map((f) => f.id), [
            'a',
            'c',
            'b',
          ]);
        },
      );

      test('remove, and removing twice', () async {
        await repo.addFavorite(const MediaItem(id: 'a'));
        await repo.removeFavorite('a');
        await repo.removeFavorite('a');
        expect(await repo.watchFavorites().first, isEmpty);
        expect(await repo.watchIsFavorite('a').first, isFalse);
      });
    });

    group('watched marks', () {
      const series = MediaItem(
        id: 's1',
        title: LocalizedText(en: 'Series'),
        kind: VideoKind.series,
      );
      // Two seasons of five: s1e1 … s2e5.
      final all = [
        for (final s in [1, 2])
          for (var n = 1; n <= 5; n++)
            Episode(id: 's${s}e$n', season: s, episode: n, duration: _min * 22),
      ];
      Episode ep(String id) => all.firstWhere((e) => e.id == id);
      Future<String> next() async {
        final watched = await repo.watchSeries('s1').first;
        return playTarget(
          series,
          watched: watched,
          episodes: all,
        ).request.videoId;
      }

      Future<void> watching(String id, {bool done = false}) => repo.save(
        _episode(
          id,
          's1',
          season: ep(id).season,
          episode: ep(id).episode,
          position: done ? _min * 22 : _min * 5,
        ),
      );
      Future<Set<String>> finished() async => {
        for (final p in (await repo.watchSeries('s1').first).values)
          if (p.isFinished) p.videoId,
      };

      test('the next episode is offered after the one marked', () async {
        await repo.markWatched(series, episodes: [ep('s1e3')]);
        expect(await next(), 's1e4');
        final row = (await repo.watchContinue().first).single;
        expect((row.videoId, row.isFinished), ('s1e3', true));
        expect(row.title.en, 'Series');
      });

      test('a mark behind the current episode moves nothing', () async {
        await watching('s2e2');
        await repo.markWatched(series, episodes: [ep('s1e2')]);
        await repo.markWatched(series, episodes: all.sublist(0, 5));
        expect(await next(), 's2e2');
        expect((await repo.watchContinue().first).single.videoId, 's2e2');
        expect((await finished()).length, 5);
      });

      test('marking the current episode, or past it, moves on', () async {
        await watching('s1e2');
        await repo.markWatched(series, episodes: [ep('s1e2')]);
        expect(await next(), 's1e3');
        await repo.markWatched(series, episodes: all.sublist(0, 7));
        expect(await next(), 's2e3');
      });

      test('filling the gaps before a finished newest episode', () async {
        await watching('s1e4', done: true);
        await repo.markWatched(series, episodes: all.sublist(0, 4));
        expect(await next(), 's1e5');
        expect((await finished()).length, 4);
      });

      test('rewatching an early one, then marking the season, goes on '
          'after the season', () async {
        await repo.markWatched(series, episodes: all.sublist(0, 5));
        final later = DateTime.now().add(const Duration(minutes: 1));
        final old = (await repo.progress('s1e1'))!;
        await repo.save(
          WatchProgress(
            videoId: old.videoId,
            seriesId: 's1',
            season: 1,
            episode: 1,
            position: _min * 5,
            duration: _min * 22,
            updatedAt: later,
            title: old.title,
          ),
        );
        expect(await next(), 's1e1');
        await repo.markWatched(series, episodes: all.sublist(0, 5));
        expect(await next(), 's2e1');
      });

      test('unwatching the newest goes back to it', () async {
        await repo.markWatched(series, episodes: all.sublist(0, 3));
        await repo.markUnwatched('s1', ['s1e3']);
        expect(await next(), 's1e3');
        await repo.markUnwatched('s1', [for (final e in all) e.id]);
        expect(await repo.watchSeries('s1').first, isEmpty);
        expect(await repo.watchContinue().first, isEmpty);
      });

      test('a movie leaves Continue watching, and Undo brings it back '
          'where it was', () async {
        await repo.save(_movie('m'));
        const movie = MediaItem(id: 'm', kind: VideoKind.movies);
        final change = await repo.markWatched(movie);
        expect(await repo.watchContinue().first, isEmpty);
        expect((await repo.progress('m'))!.isFinished, isTrue);
        await repo.restore(change);
        final back = (await repo.watchContinue().first).single;
        expect((back.position, back.isFinished), (_min * 10, false));
      });

      test('a movie of unknown length can be marked', () async {
        await repo.markWatched(
          const MediaItem(id: 'x', kind: VideoKind.movies),
        );
        expect((await repo.progress('x'))!.isFinished, isTrue);
        expect(
          (await repo.markWatched(
            const MediaItem(id: 'x', kind: VideoKind.movies),
          )).isEmpty,
          isTrue,
        );
      });

      test('Undo of a bulk mark restores every row', () async {
        await watching('s1e2');
        final change = await repo.markWatched(series, episodes: all);
        expect((await finished()).length, 10);
        await repo.restore(change);
        expect((await repo.watchSeries('s1').first).keys, ['s1e2']);
        expect(await next(), 's1e2');
        final gone = await repo.markUnwatched('s1', ['s1e2']);
        await repo.restore(gone);
        expect((await repo.progress('s1e2'))!.position, _min * 5);
      });

      test('a mark does not bring back a hidden title', () async {
        await watching('s1e1');
        await repo.hideFromContinue('s1');
        await repo.markWatched(series, episodes: all.sublist(0, 6));
        expect(await repo.watchContinue().first, isEmpty);
      });

      test('1,100 episodes at once', () async {
        final long = [
          for (var n = 1; n <= 1100; n++)
            Episode(id: 'op$n', season: 1, episode: n),
        ];
        await repo.markWatched(series, episodes: long.sublist(0, 1099));
        final watched = await repo.watchSeries('s1').first;
        expect(watched.length, 1099);
        expect(
          playTarget(series, watched: watched, episodes: long).request.videoId,
          'op1100',
        );
      });
    });

    group('new-episode checks', () {
      const series = MediaItem(id: 's1', kind: VideoKind.series);
      Future<SeriesCheck?> check() async =>
          (await repo.watchSeriesChecks().first)['s1'];

      test('only favorites; the first answer is not news', () async {
        expect(await repo.recordEpisodes('s1', {(1, 1)}), isFalse);
        expect(await check(), isNull);
        await repo.addFavorite(series);
        expect(await repo.recordEpisodes('s1', {(1, 1), (1, 2)}), isFalse);
        expect((await check())!.fresh, isEmpty);
        expect(await repo.recordEpisodes('s1', {(1, 1), (1, 2), (1, 3)}), true);
        final c = (await check())!;
        expect(c.fresh, {(1, 3)});
        expect(c.foundAt, isNotNull);
        expect(await repo.recordEpisodes('s1', {(1, 3)}), isFalse);
      });

      test('an empty or short answer never makes old episodes new', () async {
        await repo.addFavorite(series);
        await repo.recordEpisodes('s1', const {});
        await repo.recordEpisodes('s1', {(1, 1), (1, 2)});
        await repo.recordEpisodes('s1', {(1, 1)});
        await repo.recordEpisodes('s1', const {});
        expect(await repo.recordEpisodes('s1', {(1, 1), (1, 2)}), isFalse);
        expect((await check())!.fresh, isEmpty);
      });

      test('seeing the list clears it, with what it showed', () async {
        await repo.addFavorite(series);
        await repo.recordEpisodes('s1', {(1, 1)});
        await repo.recordEpisodes('s1', {(1, 1), (1, 2)});
        await repo.seenEpisodes('s1', {(1, 1), (1, 2), (1, 3)});
        expect((await check())!.fresh, isEmpty);
        expect(await repo.recordEpisodes('s1', {(1, 3)}), isFalse);
      });

      test('adding a favorite again keeps its check; removing it '
          'forgets it', () async {
        await repo.addFavorite(series);
        await repo.recordEpisodes('s1', {(1, 1)});
        await repo.addFavorite(series);
        expect(await check(), isNotNull);
        await repo.removeFavorite('s1');
        expect(await check(), isNull);
      });
    });

    test('titleIds: favorites and history, by movie or series', () async {
      await repo.addFavorite(const MediaItem(id: 'f'));
      await repo.save(_episode('e1', 's1', season: 1, episode: 1));
      await repo.save(_episode('e2', 's1', season: 1, episode: 2));
      await repo.save(_movie('m'));
      expect(await repo.titleIds(), {'f', 's1', 'm'});
    });

    group('updateTitles', () {
      setUp(() async {
        await repo.addFavorite(
          const MediaItem(
            id: 's1',
            title: LocalizedText(en: 'Old', ar: 'قديم'),
            posterUrl: 'https://img/old.jpg',
            year: 1990,
            kind: VideoKind.series,
            categories: [LocalizedText(en: 'Drama', ar: 'دراما')],
          ),
        );
        await repo.save(_episode('e1', 's1', season: 1, episode: 1));
        await repo.save(_movie('m', title: 'Movie'));
      });

      test(
        'each title language on its own; missing fields keep their value',
        () async {
          await repo.updateTitles([
            const MediaItem(
              id: 's1',
              title: LocalizedText(en: 'New'),
            ),
          ]);
          final f = (await repo.watchFavorites().first).single;
          expect(f.title, const LocalizedText(en: 'New', ar: 'قديم'));
          expect(f.posterUrl, 'https://img/old.jpg');
          expect(f.year, 1990);
          expect(
            f.categories.single,
            const LocalizedText(en: 'Drama', ar: 'دراما'),
          );
          final e1 = (await repo.progress('e1'))!;
          expect(e1.title, const LocalizedText(en: 'New', ar: 'مسلسل'));
        },
      );

      test('a fresh genre replaces the old pair whole', () async {
        await repo.updateTitles([
          const MediaItem(
            id: 's1',
            categories: [LocalizedText(en: 'Comedy')],
          ),
        ]);
        final f = (await repo.watchFavorites().first).single;
        // Never "Comedy" with the Arabic of "Drama".
        expect(f.categories.single, const LocalizedText(en: 'Comedy'));
      });

      test('posters and years; history positions stay', () async {
        await repo.updateTitles([
          const MediaItem(
            id: 's1',
            hdPosterUrl: 'https://img/new-hd.jpg',
            year: 1994,
          ),
          const MediaItem(id: 'm', posterUrl: 'https://img/m.jpg'),
          const MediaItem(
            id: 'unknown',
            title: LocalizedText(en: 'X'),
          ),
        ]);
        final f = (await repo.watchFavorites().first).single;
        expect((f.posterUrl, f.year), ('https://img/new-hd.jpg', 1994));
        final e1 = (await repo.progress('e1'))!;
        expect(e1.posterUrl, 'https://img/new-hd.jpg');
        expect(e1.position, const Duration(minutes: 5));
        final m = (await repo.progress('m'))!;
        expect((m.title.en, m.posterUrl), ('Movie', 'https://img/m.jpg'));
        expect(await repo.titleIds(), {'s1', 'm'});
      });

      test('an episode record refreshes its series', () async {
        await repo.updateTitles([
          const MediaItem(
            id: 'e7',
            rootSeriesId: 's1',
            title: LocalizedText(ar: 'جديد'),
          ),
        ]);
        expect(
          (await repo.watchFavorites().first).single.title,
          const LocalizedText(en: 'Old', ar: 'جديد'),
        );
      });
    });
  });
}

void main() {
  _contract('drift', () {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    return DriftLibraryRepository(db);
  });
  _contract('in memory', MemoryLibraryRepository.new);

  group('continueFrom', () {
    test('hidden at the same moment as the newest row: still hidden', () {
      final p = _movie('m', minute: 3);
      expect(continueFrom([p], hidden: {'m': p.updatedAt}), isEmpty);
      expect(continueFrom([p], hidden: {'m': p.updatedAt.subtract(_min)}), [p]);
    });

    test('a title that is hidden doesn\'t hide another', () {
      final a = _movie('a', minute: 2);
      final b = _movie('b', minute: 1);
      expect(continueFrom([a, b], hidden: {'a': _at(5)}), [b]);
    });
  });
}
