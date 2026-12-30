import 'dart:async';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/network/api_client.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/network/api_providers.dart';
import 'package:cinemakom/core/network/cdn.dart';
import 'package:cinemakom/core/network/reachability_providers.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:cinemakom/data/models/media_details.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/models/playback_request.dart';
import 'package:cinemakom/data/models/subtitle_choice.dart';
import 'package:cinemakom/data/models/watch_progress.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:cinemakom/data/repositories/library_repository.dart';
import 'package:cinemakom/features/player/player_controller.dart';
import 'package:cinemakom/features/player/player_engine_providers.dart';
import 'package:cinemakom/features/player/player_state.dart';
import 'package:cinemakom/features/player/subtitle_direction.dart';
import 'package:cinemakom/features/player/subtitles.dart';
import 'package:cinemakom/features/player/up_next.dart';
import 'package:cinemakom/main.dart' show noRetry;
import 'package:fake_async/fake_async.dart';
import 'package:flutter/painting.dart' show TextDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fixture.dart';
import '../../helpers/fake_downloader.dart';
import '../../helpers/fake_reachability.dart';
import '../../repositories/fake_api_client.dart';
import 'fake_engine.dart';

typedef Route = (bool Function(ApiRequest), Object? Function(ApiRequest));
typedef F = FakeApiClient;

/// Streams that stay valid, so the repository's own refresh never kicks in.
List<Map<String, String>> streams([
  List<String> qualities = const ['1080p', '720p', '480p'],
  String tag = 'a',
]) => [
  for (final q in qualities)
    {
      'resolution': q,
      'videoUrl':
          'https://cdn.shabakaty.com/$tag-$q.mp4?Expires=4070908800&Signature=S',
    },
];

bool _fresh(ApiRequest r) => r.query.containsKey('_');

const movie = PlaybackRequest(
  item: MediaItem(
    id: '7',
    title: LocalizedText(en: 'Movie'),
    kind: VideoKind.movies,
  ),
);

class Env {
  Env(this.async, this.c, this.engine, this.api, this.request);

  final FakeAsync async;
  final ProviderContainer c;
  final FakeEngine engine;
  final FakeApiClient api;
  final PlaybackRequest request;

  PlayerController get controller =>
      c.read(playerControllerProvider(request).notifier);
  PlayerState get state => c.read(playerControllerProvider(request));
  int get freshRequests => api.requests.where(_fresh).length;

  void flush([Duration d = Duration.zero]) {
    async.elapse(d);
    async.flushMicrotasks();
  }
}

Env start(
  FakeAsync async, {
  List<Route> routes = const [],
  PlaybackRequest request = movie,
  Map<String, Object> prefs = const {},
  FakeEngine? fake,
  MemoryLibraryRepository? library,
  MemoryDownloadStore? downloads,

  /// The downloaded episodes or movies, by ID, instead of [downloads].
  List<Episode>? saved,
  FakeApiClient Function(List<Route> routes) api = F.new,
  FakeReachability? reach,
}) {
  final engine = fake ?? FakeEngine();
  final client = api([
    ...routes,
    F.path('transcoddedFiles/', streams()),
    F.fixtureAt('translationFiles/', 'subtitles_movie'),
    F.fixtureAt('allVideoInfo/', 'video_info_movie'),
    F.fixtureAt('video_thumbnails/', 'thumbnails_none'),
    F.fixtureAt('videoSeason/', 'series_episodes'),
  ]);
  final c = ProviderContainer(
    retry: noRetry,
    overrides: [
      preferenceStoreProvider.overrideWith(
        (ref) =>
            MemoryPreferenceStore({PreferenceKeys.language: 'en', ...prefs}),
      ),
      apiClientProvider.overrideWithValue(client),
      if (reach != null) reachabilityProvider.overrideWithValue(reach),
      playerEngineFactoryProvider.overrideWithValue(() => engine),
      libraryRepositoryProvider.overrideWithValue(
        library ?? MemoryLibraryRepository(),
      ),
      downloadStoreProvider.overrideWithValue(
        downloads ?? MemoryDownloadStore(),
      ),
      downloaderProvider.overrideWithValue(FakeDownloader()),
      if (saved != null)
        downloadsRepositoryProvider.overrideWithValue(_Saved(saved)),
    ],
  );
  c.read(preferenceStoreProvider.future);
  async.flushMicrotasks();
  c.listen(playerControllerProvider(request), (_, _) {});
  final env = Env(async, c, engine, client, request)..flush();
  return env;
}

/// Subtitle files that take a while to arrive.
class _SlowFile extends FakeApiClient {
  _SlowFile(super.routes, this.file);

  final Future<String> file;

  @override
  Future<String> fetchText(String url) => file;
}

/// Downloads that are all there (the real files would need real time).
class _Saved implements DownloadsRepository {
  _Saved(this.episodes);

  final List<Episode> episodes;

  @override
  Future<LocalPlayback?> playable(String videoId) async =>
      episodes.any((e) => e.id == videoId)
      ? LocalPlayback(
          path: '/saved/$videoId.mp4',
          link: Uri.file('/saved/$videoId.mp4'),
          quality: '720p',
          subtitles: const [],
        )
      : null;

  @override
  Future<List<Episode>> downloadedEpisodes(String titleId) async => episodes;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Episode [n] of season [s] in [_seasonOf]'s list.
Episode _ep(int n, {int s = 1, EpisodeNumbering? numbering}) =>
    Episode(id: '${s * 100 + n}', season: s, episode: n, numbering: numbering);

/// The server's list: [count] episodes of season 1.
List<Object?> _seasonOf(int count) {
  final model = (fixture('series_episodes')! as List).first as Map;
  return [
    for (var n = 1; n <= count; n++)
      {...model, 'nb': '${100 + n}', 'season': '1', 'episodeNummer': '$n'},
  ];
}

/// The player's lines in the flight recorder.
List<String> playerLog() => [
  for (final e in EventLog.instance.recent)
    if (e.tag == 'player') e.message,
];

void main() {
  group('without Cinemana (docs/OFFLINE.md §4.7)', () {
    test('a stream that lost it goes on from the same second', () {
      fakeAsync((async) {
        final reach = FakeReachability()..start();
        async.flushMicrotasks();
        final env = start(
          async,
          reach: reach,
          api: (routes) => gated(FakeApiClient(routes), reach),
        );
        env.engine.emitReady(at: const Duration(minutes: 10));
        env.flush();
        expect(env.state.phase, PlayerPhase.ready);
        reach.lose();
        env.engine.emitError('cut');
        env.flush(const Duration(minutes: 2));
        expect(env.state.phase, PlayerPhase.failed);
        final opened = env.engine.opened.length;

        reach.comeBack();
        env.flush(const Duration(seconds: 1));
        expect(env.engine.opened, hasLength(opened + 1));
        expect(env.engine.opened.last.start, const Duration(minutes: 10));
        expect(env.engine.opened.last.play, isTrue);
        reach.dispose();
      });
    });

    PlaybackRequest episode(Episode e) => PlaybackRequest(
      item: const MediaItem(
        id: '101',
        title: LocalizedText(en: 'A show'),
        kind: VideoKind.series,
      ),
      episode: e,
    );
    const length = Duration(minutes: 22);
    const last5s = Duration(minutes: 21, seconds: 55);

    /// Episode [from] playing from the disk with [saved] downloaded.
    (Env, FakeReachability) local(
      FakeAsync async,
      List<Episode> saved, {
      bool answers = false,
    }) {
      final reach = FakeReachability(answers: answers)..start();
      // Known by now, either way
      async.elapse(const Duration(seconds: 5));
      final env = start(
        async,
        reach: reach,
        saved: saved,
        request: episode(saved.first),
        api: (routes) => gated(
          FakeApiClient([F.path('videoSeason/', _seasonOf(6)), ...routes]),
          reach,
        ),
      );
      return (env, reach);
    }

    test('a download starts at once, whatever Cinemana does', () {
      fakeAsync((async) {
        // Nothing answers, and nobody knows yet that it won't
        final engine = FakeEngine();
        final env = start(
          async,
          fake: engine,
          saved: [_ep(4), _ep(5)],
          request: episode(_ep(4)),
          api: (_) => FakeApiClient([
            ((_) => true, (_) => Completer<Object?>().future),
          ]),
        );
        expect(env.engine.opened.single.source.uri, 'file:///saved/104.mp4');
        expect(env.state.nextEpisode?.id, '105');
        expect(env.state.skipsToNext, isFalse);
      });
    });

    test("with Cinemana, a download's details and episodes join it", () {
      fakeAsync((async) {
        final (env, reach) = local(async, [_ep(4), _ep(6)], answers: true);
        env.flush();
        expect(env.engine.opened, hasLength(1));
        expect(env.state.details, isNotNull);
        expect(env.state.episodes, hasLength(6));
        expect(env.state.episodesSavedOnly, isFalse);
        expect(env.state.nextEpisode?.id, '105');
        expect(env.state.skipsToNext, isFalse);
        reach.dispose();
      });
    });

    test('the true next episode starts by itself', () {
      fakeAsync((async) {
        final (env, reach) = local(async, [_ep(4), _ep(5)]);
        env.engine.emitReady(duration: length, at: last5s);
        expect(env.state.upNext, UpNext.countdown);
        env.flush(upNextCountdown);
        expect(env.state.videoId, '105');
        expect(env.engine.opened.last.source.uri, 'file:///saved/105.mp4');
        reach.dispose();
      });
    });

    test('after a double episode, the one after both', () {
      fakeAsync((async) {
        final double = _ep(7, numbering: const EpisodeNumbering(7, last: 8));
        final (env, reach) = local(async, [double, _ep(9)]);
        expect(env.state.skipsToNext, isFalse);
        reach.dispose();
      });
    });

    test("a later one waits for a press: 4 → 6, or the next season's", () {
      for (final later in [_ep(6), _ep(1, s: 2)]) {
        fakeAsync((async) {
          final (env, reach) = local(async, [_ep(4), later]);
          env.engine.emitReady(
            duration: length,
            at: const Duration(minutes: 20, seconds: 30),
          );
          expect(env.state.upNext, UpNext.card);
          expect(env.state.skipsToNext, isTrue);
          env.engine.emitPosition(last5s);
          expect(env.state.upNext, UpNext.offer);
          env.engine.emitPosition(length);
          env.engine.emitCompleted();
          env.flush(const Duration(minutes: 5));
          expect(env.state.videoId, '104');
          expect(env.state.upNext, UpNext.offer);

          env.controller.playNext();
          env.flush();
          expect(env.state.videoId, later.id);
          reach.dispose();
        });
      }
    });

    test('back while it plays: the real next episode takes its place', () {
      fakeAsync((async) {
        final (env, reach) = local(async, [_ep(4), _ep(6)]);
        env.engine.emitReady(duration: length, at: last5s);
        expect(env.state.upNext, UpNext.offer);
        expect(env.state.details, isNull);
        final opened = env.engine.opened.length;

        reach.comeBack();
        env.flush(const Duration(seconds: 1));
        expect(env.engine.opened, hasLength(opened));
        expect(env.state.nextEpisode?.id, '105');
        expect(env.state.details, isNotNull);
        expect(env.state.upNext, UpNext.countdown);
        reach.dispose();
      });
    });

    test('gone while it plays: only what can play is next', () {
      fakeAsync((async) {
        final (env, reach) = local(async, [_ep(4), _ep(6)], answers: true);
        env.engine.emitReady(duration: length, at: last5s);
        expect(env.state.upNext, UpNext.countdown);
        reach.lose(network: false);
        env.flush(const Duration(seconds: 1));
        expect(env.state.episodes, hasLength(6));
        expect(env.state.nextEpisode?.id, '106');
        expect(env.state.upNext, UpNext.offer);
        env.flush(const Duration(minutes: 1));
        expect(env.state.videoId, '104');

        reach.comeBack();
        env.flush(const Duration(seconds: 1));
        expect(env.state.nextEpisode?.id, '105');
        expect(env.state.skipsToNext, isFalse);
        reach.dispose();
      });
    });

    test('nothing more downloaded: it just ends', () {
      fakeAsync((async) {
        final (env, reach) = local(async, [_ep(4)]);
        env.engine.emitReady(duration: length, at: last5s);
        env.engine.emitCompleted();
        env.flush(const Duration(minutes: 1));
        expect(env.state.upNext, UpNext.none);
        expect(env.state.videoId, '104');
        reach.dispose();
      });
    });

    test('a title with no stream stays that way', () {
      fakeAsync((async) {
        final reach = FakeReachability()..start();
        async.flushMicrotasks();
        final env = start(
          async,
          reach: reach,
          routes: [F.path('transcoddedFiles/', const [])],
        );
        expect(env.state.phase, PlayerPhase.failed);
        final asked = env.api.requests.length;
        reach
          ..lose()
          ..comeBack();
        env.flush(const Duration(seconds: 10));
        expect(env.api.requests, hasLength(asked));
        reach.dispose();
      });
    });
  });

  group('the flight recorder', () {
    test('a session: what changed, what was asked, at which position', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitReady(at: const Duration(minutes: 10));
        env.flush();
        env.controller.pause();
        env.flush();
        env.controller.play();
        env.flush();
        env.controller.seek(const Duration(minutes: 20));
        env.flush();
        env.engine.emitBuffering(true);
        env.flush();
        env.engine.emitBuffering(false);
        env.flush();
        env.controller.selectQuality(
          env.state.sources.firstWhere((s) => s.label == '720p'),
        );
        env.flush();
        env.engine.emitError('Failed to open https://cdn/x.mp4');
        env.flush(const Duration(seconds: 5));

        final log = playerLog();
        String first(String what) =>
            log.firstWhere((l) => l.contains(what), orElse: () => '');
        expect(log.first, startsWith('open 7'));
        expect(first('phase loading → ready'), isNotEmpty);
        expect(first('length 2:00:00'), isNotEmpty);
        expect(first('pause @ 10:00'), isNotEmpty);
        expect(first('playing true → false'), isNotEmpty);
        expect(first('seek to 20:00 @'), isNotEmpty);
        expect(
          log.lastWhere((l) => l.contains('buffering false → true')),
          endsWith('@ 20:00'),
        );
        expect(first('quality 720p'), isNotEmpty);
        expect(first('quality 1080p → 720p'), isNotEmpty);
        expect(first('engine error: Failed to open'), isNotEmpty);
        // In this order, each after the one before.
        var from = 0;
        for (final step in [
          'phase loading → ready',
          'pause @ 10:00',
          'play @ 10:00',
          'seek to 20:00 @ 10:00',
          'buffering false → true @ 20:00',
          'quality 720p @ 20:00',
          'engine error: Failed to open',
          'recover (engine error), attempt 1 @ 20:00',
        ]) {
          final i = log.indexWhere((l) => l.contains(step), from);
          expect(
            i,
            isNonNegative,
            reason: '"$step" after line $from:\n${log.join('\n')}',
          );
          from = i + 1;
        }
      });
    });

    test('a stall says why it recovers', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitReady();
        env.flush(const Duration(seconds: 20));
        expect(
          playerLog().where((l) => l.startsWith('recover (stalled)')),
          isNotEmpty,
        );
      });
    });

    test('playback moving adds no lines', () {
      fakeAsync((async) {
        // Past the fixture's intro (0–27 s): leaving it is a change.
        final env = start(async);
        env.engine.emitReady(at: const Duration(minutes: 1));
        env.flush();
        final before = playerLog().length;
        for (var s = 61; s <= 180; s++) {
          env.engine.emitPosition(Duration(seconds: s));
          env.flush(const Duration(seconds: 1));
        }
        expect(playerLog().skip(before), isEmpty);
      });
    });

    test('closing the player is a line', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitReady();
        env.flush();
        env.c.dispose();
        env.flush();
        expect(playerLog().last, startsWith('close @'));
      });
    });
  });

  test('opens the default quality with the shared headers and subtitles', () {
    fakeAsync((async) {
      final env = start(async);
      final open = env.engine.opened.single;
      expect(open.source.uri, contains('a-1080p'));
      expect(open.source.headers, ApiClient.defaultHeaders);
      expect(open.start, Duration.zero);
      expect(env.state.phase, PlayerPhase.loading);
      // Settings default: Arabic, drawn by Flutter (not styled).
      final sub = env.engine.subtitles.last!;
      expect((sub.language, sub.styled), ('ar', false));

      env.engine.emitReady();
      expect(env.state.phase, PlayerPhase.ready);
      expect(env.state.playing, isTrue);
    });
  });

  test('a missing preferred quality picks the nearest lower one', () {
    fakeAsync((async) {
      final env = start(
        async,
        routes: [
          F.path('transcoddedFiles/', streams(['2160p', '720p'])),
        ],
        prefs: {PreferenceKeys.defaultQuality: 1080},
      );
      expect(env.engine.opened.single.source.uri, contains('a-720p'));
    });
  });

  test('an early "completed" is a failure: fresh URLs, same position', () {
    fakeAsync((async) {
      final env = start(
        async,
        routes: [
          (
            (r) => r.path.startsWith('transcoddedFiles/') && _fresh(r),
            (_) => streams(const ['1080p', '720p'], 'b'),
          ),
        ],
      );
      env.engine.emitReady(at: const Duration(seconds: 16));
      env.engine.emitCompleted();
      env.flush();

      expect(env.freshRequests, 1);
      expect(env.engine.opened, hasLength(2));
      final reopen = env.engine.opened.last;
      expect(reopen.source.uri, contains('b-1080p'));
      expect(reopen.start, const Duration(seconds: 16));
      // The subtitle is set again after reopening.
      expect(env.engine.subtitles, hasLength(2));
      expect(env.state.phase, PlayerPhase.loading);
    });
  });

  test('"completed" near the end is the end', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(
        duration: const Duration(minutes: 100),
        at: const Duration(minutes: 100) - const Duration(seconds: 3),
      );
      env.engine.emitCompleted();
      env.flush();
      expect(env.state.phase, PlayerPhase.ended);
      expect(env.engine.opened, hasLength(1));
    });
  });

  /// Fails the current open [times] times, letting each retry's delay pass.
  void failOpens(Env env, int times) {
    for (var i = 0; i < times; i++) {
      env.engine.emitError('Failed to open https://cdn/x.mp4.');
      env.flush(const Duration(seconds: 10));
    }
  }

  test('open errors retry with backoff, then fail', () {
    fakeAsync((async) {
      // One quality only: nothing to move down to.
      final env = start(
        async,
        routes: [
          F.path('transcoddedFiles/', streams(const ['720p'])),
        ],
      );
      for (final delay in PlayerController.recoveryDelays) {
        env.engine.emitError('Failed to open https://cdn/x.mp4.');
        env.flush(delay);
      }
      expect(
        env.engine.opened,
        hasLength(1 + PlayerController.recoveryDelays.length),
      );
      expect(env.freshRequests, PlayerController.recoveryDelays.length);
      env.engine.emitError('Failed to open https://cdn/x.mp4.');
      env.flush();
      expect(env.state.phase, PlayerPhase.failed);
      expect(env.state.error, PlayerFailure.playback);
    });
  });

  test('a quality that keeps failing is retried, then the next one down', () {
    fakeAsync((async) {
      // ExoPlayer: it stops on an error, so each one starts a recovery.
      final env = start(async, fake: FakeEngine(errorsStopPlayback: true));
      env.engine.emitReady(at: const Duration(minutes: 5));
      env.flush();
      const retries = PlayerController.retriesBeforeLowering;
      // ExoPlayer stops on the error; each retry opens 1080p again, with a
      // fresh URL, at the same place.
      failOpens(env, retries);
      expect(env.engine.opened, hasLength(1 + retries));
      expect(env.freshRequests, retries);
      expect(env.state.quality!.height, 1080);
      expect(env.state.loweredFrom, isNull);
      expect(
        env.engine.opened.skip(1).map((o) => o.source.uri),
        everyElement(contains('1080p')),
      );

      // Its last retry failed too: 720p at once, at the same place.
      env.engine.emitError('Failed to open https://cdn/x.mp4.');
      env.flush();
      expect(env.state.quality!.height, 720);
      expect(env.state.loweredFrom!.height, 1080);
      expect(env.state.loweredWhy, QualityDrop.stream);
      expect(env.engine.opened, hasLength(2 + retries));
      expect(env.engine.opened.last.start, const Duration(minutes: 5));
      expect(
        playerLog(),
        contains(startsWith('lowering 1080p to 720p after its retries')),
      );

      // 720p plays: it stays.
      env.engine.emitReady(at: const Duration(minutes: 5, seconds: 1));
      env.flush(const Duration(seconds: 1));
      expect(env.state.phase, PlayerPhase.ready);
      expect(env.state.quality!.height, 720);
    });
  });

  test('an engine that retries opens itself gets one retry, then down', () {
    fakeAsync((async) {
      // ExoPlayer: each open already made 4 requests before its error.
      final env = start(
        async,
        fake: FakeEngine(errorsStopPlayback: true, retriesFailedOpens: true),
      );
      failOpens(env, PlayerController.retriesBeforeLoweringSelfRetrying);
      expect(env.state.quality!.height, 1080);
      expect(env.freshRequests, 1);
      env.engine.emitError('Failed to open https://cdn/x.mp4.');
      env.flush();
      expect(env.state.quality!.height, 720);
      expect(env.state.loweredWhy, QualityDrop.stream);
      // 720p gets the same single retry; 480p, the lowest, every delay.
      failOpens(env, PlayerController.retriesBeforeLoweringSelfRetrying + 1);
      expect(env.state.quality!.height, 480);
      failOpens(env, PlayerController.recoveryDelays.length);
      expect(env.state.phase, isNot(PlayerPhase.failed));
      failOpens(env, 1);
      expect(env.state.phase, PlayerPhase.failed);
    });
  });

  test('every quality gets its retries before playback fails', () {
    fakeAsync((async) {
      final env = start(async);
      const retries = PlayerController.retriesBeforeLowering;
      final heights = <int>[];
      env.c.listen(
        playerControllerProvider(env.request).select((s) => s.quality),
        (_, q) => heights.add(q!.height!),
      );
      // 1080p and 720p: their retries, then one more failure moves down.
      failOpens(env, retries + 1);
      failOpens(env, retries + 1);
      expect(env.state.quality!.height, 480);
      expect(env.state.phase, isNot(PlayerPhase.failed));
      // 480p is the lowest: every recovery delay, then the error view.
      failOpens(env, PlayerController.recoveryDelays.length);
      expect(env.state.phase, isNot(PlayerPhase.failed));
      failOpens(env, 1);
      expect(env.state.phase, PlayerPhase.failed);
      expect(env.state.error, PlayerFailure.playback);
      expect(heights.toSet(), {1080, 720, 480});
      expect(
        env.engine.opened,
        hasLength(
          1 + 2 * (retries + 1) + PlayerController.recoveryDelays.length,
        ),
      );
    });
  });

  test('a quality that plays again after a retry is kept', () {
    fakeAsync((async) {
      // ExoPlayer: it stops on an error, so each one starts a recovery.
      final env = start(async, fake: FakeEngine(errorsStopPlayback: true));
      env.engine.emitReady(at: const Duration(minutes: 5));
      env.flush();
      for (var round = 0; round < 3; round++) {
        // Fails twice, plays long enough to count as recovered, and again.
        failOpens(env, PlayerController.retriesBeforeLowering - 1);
        final at = env.engine.opened.last.start;
        env.engine.emitReady(at: at + const Duration(seconds: 1));
        for (var s = 2; s <= 32; s++) {
          env.engine.emitPosition(at + Duration(seconds: s));
          env.flush(const Duration(seconds: 1));
        }
      }
      expect(env.state.quality!.height, 1080);
      expect(env.state.loweredFrom, isNull);
      expect(env.state.phase, PlayerPhase.ready);
    });
  });

  test('on mpv an open that never starts is lowered the same way', () {
    fakeAsync((async) {
      // A failed open stays "buffering" (PLAYER.md §13): the watchdog
      // reopens it, and after the retries moves down.
      final env = start(async);
      const retries = PlayerController.retriesBeforeLowering;
      for (var s = 0; s < 600 && env.state.quality!.height == 1080; s++) {
        env.flush(const Duration(seconds: 1));
      }
      expect(env.state.quality!.height, 720);
      expect(env.state.loweredWhy, QualityDrop.stream);
      expect(
        playerLog().where((l) => l.startsWith('recover (stalled)')),
        hasLength(retries + 1),
      );
    });
  });

  test('the next episode stays at the quality it was lowered to', () {
    fakeAsync((async) {
      const series = PlaybackRequest(
        item: MediaItem(
          id: '4328',
          title: LocalizedText(en: 'Friends'),
          kind: VideoKind.series,
        ),
      );
      final env = start(async, request: series);
      failOpens(env, PlayerController.retriesBeforeLowering + 1);
      expect(env.state.quality!.height, 720);
      env.controller.playEpisode(env.state.episodes[1]);
      env.flush();
      expect(env.engine.opened.last.source.uri, contains('720p'));
      // A new episode starts without the old note.
      expect(env.state.loweredFrom, isNull);
    });
  });

  test('a decoder error moves down one quality, then fails at the bottom', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(at: const Duration(minutes: 5));
      env.engine.emitError('decoder: renderer');
      env.flush();
      expect(env.state.quality!.height, 720);
      expect(env.state.loweredFrom!.height, 1080);
      expect(env.engine.opened.last.start, const Duration(minutes: 5));

      env.engine.emitError('decoder: renderer');
      env.flush();
      expect(env.state.quality!.height, 480);
      // Nothing lower: the usual recovery, which keeps failing.
      for (final delay in PlayerController.recoveryDelays) {
        env.engine.emitError('decoder: renderer');
        env.flush(delay);
      }
      env.engine.emitError('decoder: renderer');
      env.flush();
      expect(env.state.phase, PlayerPhase.failed);
    });
  });

  group('the node that serves the file (API.md §3, Node failures)', () {
    String front(String q) =>
        'https://cdn.shabakaty.com/a-$q.mp4?Expires=4070908800&Signature=S';
    String node(String q) =>
        'https://cndw1.shabakaty.com/a-$q.mp4?Expires=4070908800&Signature=S';
    Route served(String q) => F.path(
      'probe:${front(q)}',
      ProbeServed(url: node(q), size: 1, etag: null),
    );
    Route gone(String q) => F.path('probe:${front(q)}', const ProbeGone());

    test('a file the front refuses opens on the node that serves it', () {
      fakeAsync((async) {
        // The Gallerist's 4K: the front answers 503 or sends it to cndw2,
        // which answers 503; cndw1 serves it.
        final env = start(async, routes: [served('1080p')]);
        final open = env.engine.opened.single;
        expect(open.source.uri, node('1080p'));
        expect(open.source.headers, ApiClient.defaultHeaders);
        expect(env.api.probes.single.$1, front('1080p'));
        // The quality is still the API's stream: menus and retries match it.
        expect(env.state.quality!.url, front('1080p'));
      });
    });

    test('a quality no node serves drops one step at once', () {
      fakeAsync((async) {
        final env = start(async, routes: [gone('1080p'), served('720p')]);
        expect(env.engine.opened.single.source.uri, node('720p'));
        expect(env.state.quality!.height, 720);
        expect(env.state.loweredFrom!.height, 1080);
        expect(env.state.loweredWhy, QualityDrop.stream);
        // No retries were spent on a file that isn't there.
        expect(env.freshRequests, 0);
        expect(playerLog(), contains(startsWith('no node serves 1080p')));
      });
    });

    test('the lowest quality no node serves still gets the usual recovery', () {
      fakeAsync((async) {
        final env = start(
          async,
          routes: [
            F.path('transcoddedFiles/', streams(['480p'])),
            gone('480p'),
          ],
        );
        expect(env.engine.opened.single.source.uri, front('480p'));
        expect(env.state.phase, PlayerPhase.loading);
        failOpens(env, PlayerController.recoveryDelays.length);
        expect(env.state.phase, isNot(PlayerPhase.failed));
        failOpens(env, 1);
        expect(env.state.phase, PlayerPhase.failed);
      });
    });

    test('offline or expired, the API\'s URL is opened as it is', () {
      fakeAsync((async) {
        final env = start(
          async,
          routes: [F.path('probe:', const ProbeRefused(403))],
        );
        expect(env.engine.opened.single.source.uri, front('1080p'));
      });
      fakeAsync((async) {
        // No probe route: the fake answers as offline.
        final env = start(async);
        expect(env.engine.opened.single.source.uri, front('1080p'));
      });
    });

    test('a URL off the CDN is opened without looking', () {
      fakeAsync((async) {
        final env = start(
          async,
          routes: [
            F.path('transcoddedFiles/', [
              {
                'resolution': '1080p',
                'videoUrl': 'http://127.0.0.1:8765/clip.mp4',
              },
            ]),
          ],
        );
        expect(env.api.probes, isEmpty);
        expect(
          env.engine.opened.single.source.uri,
          'http://127.0.0.1:8765/clip.mp4',
        );
      });
    });

    test('a node that doesn\'t answer in time is not waited for', () {
      fakeAsync((async) {
        final env = start(async, api: _HeldProbes.new);
        expect(env.engine.opened, isEmpty);
        env.flush(PlayerController.nodeLookupLimit);
        expect(env.engine.opened.single.source.uri, front('1080p'));
      });
    });

    test('a retry looks again, with the fresh URL', () {
      fakeAsync((async) {
        final env = start(
          async,
          routes: [served('1080p')],
          fake: FakeEngine(errorsStopPlayback: true),
        );
        env.engine.emitReady(at: const Duration(minutes: 5));
        env.flush();
        failOpens(env, 1);
        expect(env.freshRequests, 1);
        expect(env.api.probes, hasLength(2));
        expect(env.engine.opened.last.source.uri, node('1080p'));
        expect(env.engine.opened.last.start, const Duration(minutes: 5));
      });
    });

    test('an open overtaken while its node is looked for is dropped', () {
      fakeAsync((async) {
        final env = start(async, api: _HeldProbes.new);
        final api = env.api as _HeldProbes;
        final hd = env.state.sources.firstWhere((s) => s.height == 720);
        env.controller.selectQuality(hd);
        env.flush();
        expect(api.held, hasLength(2));
        api.held[1].complete(
          ProbeServed(url: node('720p'), size: 1, etag: null),
        );
        env.flush();
        api.held[0].complete(
          ProbeServed(url: node('1080p'), size: 1, etag: null),
        );
        env.flush();
        expect(env.engine.opened.single.source.uri, node('720p'));
      });
    });

    test('engine errors are logged without the URL\'s query', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitError(
          'Failed to open https://cdn.shabakaty.com/a.mp4?response-content-'
          'disposition=attachment%3B&AWSAccessKeyId=K&Expires=1&Signature=S.',
        );
        env.flush();
        final line = playerLog().firstWhere((l) => l.contains('engine error'));
        expect(
          line,
          startsWith(
            'engine error: Failed to open '
            'https://cdn.shabakaty.com/a.mp4?…',
          ),
        );
        expect(line, isNot(contains('Signature')));
        expect(line, isNot(contains('AWSAccessKeyId')));
      });
    });
  });

  test('errors while playing are left to the player', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady();
      env.engine.emitError('tcp: Connection reset by peer');
      env.flush(const Duration(seconds: 3));
      expect(env.engine.opened, hasLength(1));
      expect(env.state.phase, PlayerPhase.ready);
    });
  });

  test('ExoPlayer stops on errors: reopened at once, paused too', () {
    fakeAsync((async) {
      final env = start(
        async,
        fake: FakeEngine(
          supportsStyledSubtitles: false,
          errorsStopPlayback: true,
        ),
        routes: [
          (
            (r) => r.path.startsWith('transcoddedFiles/') && _fresh(r),
            (_) => streams(const ['1080p', '720p'], 'b'),
          ),
        ],
      );
      env.engine.emitReady(at: const Duration(minutes: 42));
      env.controller.pause();
      env.engine.emitError('Source error: HTTP 403');
      env.flush(PlayerController.recoveryDelays.first);

      expect(env.freshRequests, 1);
      expect(env.engine.opened, hasLength(2));
      final reopen = env.engine.opened.last;
      expect(reopen.source.uri, contains('b-1080p'));
      expect(reopen.start, const Duration(minutes: 42));
      expect(reopen.play, isFalse);
    });
  });

  test('the watchdog reopens a stalled stream, but not a paused one', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(at: const Duration(minutes: 5));

      env.controller.pause();
      env.flush(const Duration(seconds: 30));
      expect(env.engine.opened, hasLength(1));

      env.controller.play();
      env.flush(
        const Duration(seconds: PlayerController.stallLimitPlaying + 1),
      );
      expect(env.engine.opened, hasLength(2));
      expect(env.engine.opened.last.start, const Duration(minutes: 5));
    });
  });

  test('a failure refreshing the URLs shows the API error', () {
    fakeAsync((async) {
      final env = start(
        async,
        routes: [
          (
            (r) => r.path.startsWith('transcoddedFiles/') && _fresh(r),
            (_) => offline,
          ),
        ],
      );
      env.engine.emitReady();
      env.engine.emitCompleted();
      env.flush();
      expect(env.state.phase, PlayerPhase.failed);
      expect(env.state.error, isA<ApiException>());
    });
  });

  test('loading errors: API failure, and no streams at all', () {
    fakeAsync((async) {
      var env = start(async, routes: [F.path('transcoddedFiles/', offline)]);
      expect(env.state.phase, PlayerPhase.failed);
      expect(env.state.error, isA<ApiException>());
      expect(env.engine.opened, isEmpty);

      env = start(async, routes: [F.path('transcoddedFiles/', <Object?>[])]);
      expect(env.state.error, PlayerFailure.unavailable);
    });
  });

  test('switching quality keeps the position, pause and subtitle', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(at: const Duration(minutes: 10));
      env.controller.pause();
      env.flush();
      final hd = env.state.sources.firstWhere((s) => s.height == 720);
      env.controller.selectQuality(hd);
      env.flush();

      final reopen = env.engine.opened.last;
      expect(reopen.source.uri, contains('a-720p'));
      expect(reopen.start, const Duration(minutes: 10));
      expect(reopen.play, isFalse);
      expect(env.engine.subtitles.last!.language, 'ar');

      // Opened paused: ready once buffered, and the watchdog stays quiet.
      env.engine.emitReady(at: const Duration(minutes: 10));
      env.flush(const Duration(seconds: 30));
      expect(env.state.phase, PlayerPhase.ready);
      expect(env.engine.opened, hasLength(2));
    });
  });

  test(
    'plain subtitle text is passed on; styled and failed tracks are not',
    () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitSubtitleText([' مرحبا ', '']);
        expect(env.controller.subtitleLines.value, ['مرحبا']);

        env.engine.emitSubtitleError();
        expect(env.state.subtitle.isOff, isTrue);
        expect(env.state.subtitleFailed, isTrue);
        env.engine.emitSubtitleText(['x']);
        expect(env.controller.subtitleLines.value, isEmpty);
      });
    },
  );

  group('the subtitle direction', () {
    const typedLeftToRight = '1\n00:00:01,000 --> 00:00:02,000\n.عدت\n\n';
    const inOrder = '1\n00:00:01,000 --> 00:00:02,000\nعدت.\n\n';
    Route file(String part, Object text) =>
        ((r) => r.path.contains(part), (_) => text);

    test('Auto asks the file, and puts its lines in reading order', () {
      fakeAsync((async) {
        final env = start(
          async,
          routes: [file('_ar_transfile.srt', typedLeftToRight)],
        );
        env.engine.emitReady();
        env.engine.emitSubtitleText(['.أحاول', '...نعم']);
        env.flush();
        expect(env.controller.subtitleLines.value, ['أحاول.', 'نعم...']);

        // As the file has them, for the layer to lay out.
        env.controller.setSubtitleDirection(SubtitleDirection.ltr);
        env.flush();
        expect(env.controller.subtitleLines.value, ['.أحاول', '...نعم']);
        env.controller.setSubtitleDirection(SubtitleDirection.auto);
        env.flush();
        expect(env.controller.subtitleLines.value, ['أحاول.', 'نعم...']);
      });
    });

    test('a line on screen is put right once the file is read', () {
      fakeAsync((async) {
        final text = Completer<String>();
        final env = start(
          async,
          api: (routes) => _SlowFile(routes, text.future),
        );
        env.engine.emitReady();
        env.engine.emitSubtitleText(['...نعم']);
        expect(env.controller.subtitleLines.value, ['...نعم']);
        text.complete(typedLeftToRight);
        env.flush();
        expect(env.controller.subtitleLines.value, ['نعم...']);
      });
    });

    test('a file that can\'t be read leaves each line to itself', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitReady();
        env.engine.emitSubtitleText(['.أحاول', '...نعم']);
        env.flush();
        expect(env.controller.subtitleLines.value, ['أحاول.', '...نعم']);
        expect(env.state.subtitleFailed, isFalse);
      });
    });

    test('a pick holds for its language only', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitReady();
        SubtitleOption of(String code) =>
            env.state.subtitles.firstWhere((o) => o.languageCode == code);
        env.controller.setSubtitleDirection(SubtitleDirection.rtl);
        env.controller.selectSubtitle(of('en'));
        env.flush();
        expect(env.state.subtitleDirection, SubtitleDirection.auto);
        env.controller.selectSubtitle(of('ar'));
        env.flush();
        expect(env.state.subtitleDirection, SubtitleDirection.rtl);
      });
    });

    test('a styled file in reading order is laid out right to left', () {
      fakeAsync((async) {
        for (final (text, expected) in [
          (inOrder, TextDirection.rtl),
          (typedLeftToRight, null),
        ]) {
          final env = start(
            async,
            routes: [
              F.fixtureAt('translationFiles/', 'subtitles_special'),
              file('.ass', text),
            ],
          );
          env.engine.emitReady();
          expect(env.engine.styledDirection, isNull);
          env.controller.selectSubtitle(
            env.state.subtitles.firstWhere((o) => o.isStyled),
          );
          env.flush();
          expect(env.engine.styledDirection, expected);
          env.controller.setSubtitleDirection(SubtitleDirection.ltr);
          env.flush();
          expect(env.engine.styledDirection, TextDirection.ltr);
        }
      });
    });
  });

  test('a quality switch ignores the old stream while the new one opens '
      '(its last positions are not where the new one lands)', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(at: const Duration(minutes: 44, seconds: 57));
      env.flush();
      final hold = env.engine.holdOpen = Completer<void>();
      env.controller.selectQuality(
        env.state.sources.firstWhere((s) => s.label == '720p'),
      );
      env.flush();
      // mpv hasn't started the new file yet: the old one plays on.
      env.engine
        ..emitPosition(const Duration(minutes: 44, seconds: 58))
        ..emitBuffering(false);
      env.flush();
      expect(env.state.phase, PlayerPhase.loading);

      // The new file, before it has sought to the switch point.
      hold.complete();
      env.flush();
      env.engine.emitPosition(Duration.zero);
      env.flush();
      expect(
        env.controller.position.value,
        const Duration(minutes: 44, seconds: 57),
      );
      expect(env.state.phase, PlayerPhase.loading);

      env.engine.emitReady(at: const Duration(minutes: 44, seconds: 56));
      env.engine.emitPosition(const Duration(minutes: 44, seconds: 58));
      env.flush();
      expect(env.state.phase, PlayerPhase.ready);
      expect(
        env.controller.position.value,
        const Duration(minutes: 44, seconds: 58),
      );
    });
  });

  test('while a new stream opens, the clock stays where it opens, not 0:00 '
      '(mpv reports 0 until the file has loaded)', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(at: const Duration(minutes: 108));
      env.flush();
      env.controller.selectQuality(
        env.state.sources.firstWhere((s) => s.label == '720p'),
      );
      env.flush();
      // The new file, before it has loaded and sought to the switch point.
      env.engine.emitPosition(Duration.zero);
      env.flush();
      expect(env.controller.position.value, const Duration(minutes: 108));
      expect(env.state.phase, PlayerPhase.loading);

      // Loaded: mpv lands on the keyframe a little before, and plays on.
      env.engine.emitReady(at: const Duration(minutes: 107, seconds: 58));
      env.flush();
      expect(
        env.controller.position.value,
        const Duration(minutes: 107, seconds: 58),
      );
      env.engine.emitPosition(const Duration(minutes: 108, seconds: 1));
      env.flush();
      expect(env.state.phase, PlayerPhase.ready);
      expect(
        env.controller.position.value,
        const Duration(minutes: 108, seconds: 1),
      );
    });
  });

  test('a resumed video doesn\'t show 0:00 before it lands on its place', () {
    fakeAsync((async) {
      final library = MemoryLibraryRepository([
        WatchProgress(
          videoId: '7',
          position: const Duration(minutes: 14),
          duration: const Duration(minutes: 100),
          updatedAt: DateTime(2026, 11, 19),
          title: const LocalizedText(en: 'Movie'),
        ),
      ]);
      final env = start(async, library: library);
      env.engine.emitPosition(Duration.zero);
      env.flush();
      expect(env.controller.position.value, const Duration(minutes: 14));
    });
  });

  test('an episode switch keeps the chosen quality, subtitle and speed', () {
    fakeAsync((async) {
      const series = PlaybackRequest(
        item: MediaItem(
          id: '4328',
          title: LocalizedText(en: 'Friends'),
          kind: VideoKind.series,
        ),
      );
      final env = start(async, request: series);
      expect(env.state.episodes, isNotEmpty);

      final english = env.state.subtitles.firstWhere(
        (o) => o.languageCode == 'en',
      );
      env.controller
        ..selectQuality(env.state.sources.firstWhere((s) => s.height == 480))
        ..selectSubtitle(english)
        ..setSpeed(1.5);
      env.flush();

      final next = env.state.episodes[1];
      env.controller.playEpisode(next);
      env.flush();
      expect(env.state.videoId, next.id);
      expect(env.engine.opened.last.source.uri, contains('a-480p'));
      expect(env.engine.subtitles.last!.language, 'en');
      expect(env.state.speed, 1.5);
      expect(env.engine.rate, 1.5);
    });
  });

  test('a quality switch keeps speed, subtitle delay and fit', () {
    fakeAsync((async) {
      final env = start(async);
      env.engine.emitReady(at: const Duration(minutes: 4));
      env.controller
        ..setSpeed(1.25)
        ..nudgeSubtitleDelay(const Duration(milliseconds: 500))
        ..nudgeSubtitleDelay(const Duration(milliseconds: 500))
        ..setFit(VideoFit.fill);
      env.flush();
      env.controller.selectQuality(
        env.state.sources.firstWhere((s) => s.height == 480),
      );
      env.flush();

      expect(env.engine.opened.last.start, const Duration(minutes: 4));
      expect(env.engine.opened.last.play, isTrue);
      expect(env.state.speed, 1.25);
      expect(env.engine.rate, 1.25);
      expect(env.state.subtitleDelay, const Duration(seconds: 1));
      expect(env.engine.subtitleDelay, const Duration(seconds: 1));
      expect(env.state.fit, VideoFit.fill);
      expect(env.engine.subtitles.last!.language, 'ar');
    });
  });

  test('the subtitle delay steps, resets and stays within a minute', () {
    fakeAsync((async) {
      final env = start(async);
      env.controller.nudgeSubtitleDelay(const Duration(milliseconds: -500));
      env.flush();
      expect(env.engine.subtitleDelay, const Duration(milliseconds: -500));
      env.controller.setSubtitleDelay(const Duration(minutes: 5));
      env.flush();
      expect(env.state.subtitleDelay, const Duration(seconds: 60));
      env.controller.setSubtitleDelay(Duration.zero);
      env.flush();
      expect(env.engine.subtitleDelay, Duration.zero);
    });
  });

  test('a missing language is said once, until a video has it again', () {
    fakeAsync((async) {
      // Episodes 2, 3 and 5 have no Arabic.
      var ids = const <String>[];
      Object? files(ApiRequest r) {
        final json = {...fixture('subtitles_movie') as Map<String, dynamic>};
        final id = r.path.split('/').last;
        if (!const [1, 2, 4].contains(ids.indexOf(id))) return json;
        json['translations'] = [
          for (final t in json['translations'] as List)
            if ((t as Map)['name'] != 'arabic') t,
        ];
        return json
          ..remove('arTranslationFile')
          ..remove('arTranslationFilePath');
      }

      final env = start(
        async,
        request: const PlaybackRequest(
          item: MediaItem(id: '4328', kind: VideoKind.series),
        ),
        routes: [((r) => r.path.contains('translationFiles/'), files)],
      );
      ids = [for (final e in env.state.episodes) e.id];
      final said = <String?>[];
      for (final (i, episode) in env.state.episodes.take(5).indexed) {
        if (i > 0) env.controller.playEpisode(episode);
        env.flush();
        said.add(env.state.missingSubtitle);
        if (said.last != null) env.controller.missingSubtitleSaid();
      }
      expect(said, [null, 'ar', null, null, 'ar']);
    });
  });

  group('subtitle choices are remembered', () {
    const series = PlaybackRequest(
      item: MediaItem(
        id: '4328',
        title: LocalizedText(en: 'Friends'),
        kind: VideoKind.series,
      ),
    );
    const second = Duration(seconds: 1);
    SubtitleOption of(Env env, String key) =>
        env.state.subtitles.firstWhere((o) => o.key == key);

    test('the track and direction for the title, the delay for the video', () {
      fakeAsync((async) {
        final library = MemoryLibraryRepository();
        final first = start(async, request: series, library: library);
        first.controller
          ..setSubtitleDirection(SubtitleDirection.ltr)
          ..setSubtitleDelay(-second)
          ..selectSubtitle(of(first, 'en'))
          ..setSubtitleDelay(second);
        first.flush();
        final next = first.state.episodes[1];
        first.c.dispose();

        // Another evening: the same episode.
        final again = start(async, request: series, library: library);
        expect(again.state.subtitle.key, 'en');
        expect(again.engine.subtitles.last!.language, 'en');
        expect(again.state.subtitleDelay, second);
        expect(again.engine.subtitleDelay, second);
        // Each track has its own delay and direction.
        again.controller.selectSubtitle(of(again, 'ar'));
        again.flush();
        expect(again.state.subtitleDirection, SubtitleDirection.ltr);
        expect(again.engine.subtitleDelay, -second);

        // The next episode: the choice stays, the delay was the old file's.
        again.controller.playEpisode(next);
        again.flush();
        expect(again.state.subtitle.key, 'ar');
        expect(again.state.subtitleDirection, SubtitleDirection.ltr);
        expect(again.state.subtitleDelay, Duration.zero);
        expect(again.engine.subtitleDelay, Duration.zero);
        again.c.dispose();

        // Another title: Settings.
        final other = start(async, library: library);
        expect(other.state.subtitle.key, 'ar');
        expect(other.state.subtitleDirection, SubtitleDirection.auto);
      });
    });

    test('Auto, no delay and Off are remembered too', () {
      fakeAsync((async) {
        final library = MemoryLibraryRepository();
        final first = start(async, library: library);
        first.controller
          ..setSubtitleDirection(SubtitleDirection.rtl)
          ..setSubtitleDirection(SubtitleDirection.auto)
          ..setSubtitleDelay(second)
          ..setSubtitleDelay(Duration.zero)
          ..selectSubtitle(const SubtitleOption.off());
        first
          ..flush()
          ..c.dispose();
        final again = start(async, library: library);
        expect(again.state.subtitle.isOff, isTrue);
        again.controller.selectSubtitle(of(again, 'ar'));
        again.flush();
        expect(again.state.subtitleDirection, SubtitleDirection.auto);
        expect(again.state.subtitleDelay, Duration.zero);
      });
    });

    test('a track this video lacks leaves it to Settings, and is kept', () {
      fakeAsync((async) {
        final library = MemoryLibraryRepository();
        library.choices['7'] = const SubtitleChoice(track: 'ar/styled');
        final env = start(async, library: library);
        expect(env.state.subtitle.key, 'ar');
        expect(library.choices['7']!.track, 'ar/styled');
      });
    });

    test('C without subtitles to choose from is not remembered as Off', () {
      fakeAsync((async) {
        final library = MemoryLibraryRepository();
        final env = start(
          async,
          library: library,
          routes: [
            F.path('translationFiles/', const <String, Object>{}),
            F.path('allVideoInfo/', const <String, Object>{}),
          ],
        );
        expect(env.state.subtitles, hasLength(1));
        env.controller.nextSubtitle();
        env.flush();
        expect(library.choices, isEmpty);
      });
    });
  });

  test('the fit cycles Fit, Fill, Stretch', () {
    fakeAsync((async) {
      final env = start(async);
      expect(env.state.fit, VideoFit.fit);
      expect(env.controller.cycleFit(), VideoFit.fill);
      expect(env.controller.cycleFit(), VideoFit.stretch);
      expect(env.controller.cycleFit(), VideoFit.fit);
    });
  });

  test('the subtitle size setting sizes libass, also when it changes', () {
    fakeAsync((async) {
      final env = start(async, prefs: {PreferenceKeys.subtitleSize: 'small'});
      expect(env.engine.subtitleScale, 0.85);
      env.c.read(settingsProvider.notifier).setSubtitleSize(SubtitleSize.large);
      env.flush();
      expect(env.engine.subtitleScale, 1.2);
    });
  });

  test('the next episode starts at 0, though the old one plays on', () {
    fakeAsync((async) {
      const series = PlaybackRequest(
        item: MediaItem(
          id: '4328',
          title: LocalizedText(en: 'Friends'),
          kind: VideoKind.series,
        ),
      );
      final env = start(async, request: series);
      env.engine.emitReady(at: const Duration(minutes: 12));
      env.controller.playEpisode(env.state.episodes[1]);
      // The old file is still playing while the new streams load.
      env.engine.emitPosition(const Duration(minutes: 12, seconds: 1));
      env.flush();
      expect(env.engine.opened.last.start, Duration.zero);
      expect(env.controller.position.value, Duration.zero);
    });
  });

  test('styled subtitles are offered only where the engine draws them', () {
    fakeAsync((async) {
      final routes = [F.fixtureAt('translationFiles/', 'subtitles_special')];
      final mpv = start(async, routes: routes);
      expect(mpv.state.subtitles.where((o) => o.isStyled), isNotEmpty);

      final exo = start(
        async,
        routes: routes,
        fake: FakeEngine(supportsStyledSubtitles: false),
      );
      expect(exo.state.subtitles.where((o) => o.isStyled), isEmpty);
      expect(exo.state.subtitles.where((o) => o.languageCode == 'ar'), [
        isA<Object>(),
      ]);
    });
  });

  test('resumes a saved position, and Start over goes back to 0', () {
    fakeAsync((async) {
      final library = MemoryLibraryRepository([
        WatchProgress(
          videoId: '7',
          position: const Duration(minutes: 14),
          duration: const Duration(minutes: 100),
          updatedAt: DateTime(2026, 11, 19),
          title: const LocalizedText(en: 'Movie'),
        ),
      ]);
      final env = start(async, library: library);
      expect(env.engine.opened.single.start, const Duration(minutes: 14));
      expect(env.state.resumedFrom, const Duration(minutes: 14));

      env.engine.emitReady(at: const Duration(minutes: 14, seconds: 1));
      env.controller.startOver();
      env.flush();
      expect(env.engine.seeks.last, Duration.zero);
      expect(env.state.resumedFrom, isNull);
    });
  });

  test('saves every 10 s while playing, on pause, and finished at the end', () {
    fakeAsync((async) {
      final library = MemoryLibraryRepository();
      final env = start(async, library: library);
      // Nothing is saved before the file opened.
      expect(library.rows, isEmpty);

      env.engine.emitReady(
        duration: const Duration(minutes: 100),
        at: const Duration(minutes: 5),
      );
      env.flush(const Duration(seconds: 10));
      final saved = library.rows['7']!;
      expect(saved.position, const Duration(minutes: 5));
      expect(saved.duration, const Duration(minutes: 100));
      expect(saved.kind, VideoKind.movies);
      expect(saved.title.en, 'Movie');
      expect(saved.seriesId, isNull);

      env.engine.emitPosition(const Duration(minutes: 6));
      env.controller.pause();
      env.flush();
      expect(library.rows['7']!.position, const Duration(minutes: 6));
      expect(library.rows['7']!.isFinished, isFalse);

      env.engine.emitPosition(const Duration(minutes: 100));
      env.engine.emitCompleted();
      env.flush();
      expect(env.state.phase, PlayerPhase.ended);
      expect(library.rows['7']!.isFinished, isTrue);
    });
  });

  test('a short look at a watched video does not un-watch it', () {
    fakeAsync((async) {
      final library = MemoryLibraryRepository([
        WatchProgress(
          videoId: '7',
          position: const Duration(minutes: 100),
          duration: const Duration(minutes: 100),
          updatedAt: DateTime(2026, 11, 19),
          title: const LocalizedText(en: 'Movie'),
        ),
      ]);
      final env = start(async, library: library);
      env.engine.emitReady(
        duration: const Duration(minutes: 100),
        at: const Duration(seconds: 12),
      );
      env.controller.pause();
      env.flush(const Duration(seconds: 10));
      expect(library.rows['7']!.isFinished, isTrue);

      env.engine.emitPosition(const Duration(seconds: 40));
      env.controller.saveProgress();
      env.flush();
      expect(library.rows['7']!.position, const Duration(seconds: 40));
      expect(library.rows['7']!.isFinished, isFalse);
    });
  });

  test('an episode is saved with its series, season and number', () {
    fakeAsync((async) {
      const series = PlaybackRequest(
        item: MediaItem(
          id: '4328',
          title: LocalizedText(en: 'Friends'),
          kind: VideoKind.series,
        ),
      );
      final library = MemoryLibraryRepository();
      final env = start(async, request: series, library: library);
      final playing = env.state.episodes.first;
      env.controller.playEpisode(playing);
      env.flush();
      env.engine.emitReady(at: const Duration(minutes: 3));
      env.controller.playEpisode(env.state.episodes[1]);
      env.flush();
      final first = library.rows[playing.id]!;
      expect(first.seriesId, '4328');
      expect((first.season, first.episode), (playing.season, playing.episode));
      expect(first.position, const Duration(minutes: 3));
      expect(first.kind, VideoKind.series);
    });
  });

  test('closing the player disposes the engine', () {
    fakeAsync((async) {
      final env = start(async);
      env.c.dispose();
      env.flush();
      expect(env.engine.disposed, isTrue);
    });
  });
  group('Up next (PLAYER.md §7.7)', () {
    const friends = PlaybackRequest(
      item: MediaItem(
        id: '4328',
        title: LocalizedText(en: 'Friends'),
        kind: VideoKind.series,
      ),
    );
    const length = Duration(minutes: 22);
    const last5s = Duration(minutes: 21, seconds: 55);

    /// Friends, playing its first episode (the fixture has six, one per
    /// season).
    Env series(
      FakeAsync async, {
      Map<String, Object> prefs = const {},
      List<Route> routes = const [],
    }) {
      final env = start(async, request: friends, prefs: prefs, routes: routes);
      env.controller.playEpisode(env.state.episodes.first);
      env.flush();
      return env;
    }

    test('the card shows at the finished point, then counts down', () {
      fakeAsync((async) {
        final env = series(async);
        final second = env.state.episodes[1];
        env.engine.emitReady(duration: length, at: const Duration(minutes: 19));
        expect(env.state.upNext, UpNext.none);

        env.engine.emitPosition(const Duration(minutes: 20, seconds: 30));
        expect(env.state.upNext, UpNext.card);

        env.engine.emitPosition(last5s);
        expect(env.state.upNext, UpNext.countdown);
        env.flush(upNextCountdown - const Duration(seconds: 1));
        expect(env.state.videoId, env.state.episodes.first.id);

        env.flush(const Duration(seconds: 1));
        expect(env.state.videoId, second.id);
        expect(env.state.upNext, UpNext.none);
        expect(env.engine.opened.last.start, Duration.zero);
      });
    });

    test('pause stops the countdown; Hide and a seek back hide the card', () {
      fakeAsync((async) {
        final env = series(async);
        final first = env.state.episodes.first.id;
        env.engine.emitReady(duration: length, at: last5s);
        env.controller.pause();
        env.flush(const Duration(seconds: 30));
        expect(env.state.upNext, UpNext.card);
        expect(env.state.videoId, first);

        env.controller.seek(const Duration(minutes: 5));
        env.flush();
        expect(env.state.upNext, UpNext.none);

        env.controller
          ..seek(last5s)
          ..play();
        env.flush();
        expect(env.state.upNext, UpNext.countdown);
        env.controller.hideUpNext();
        env.flush(const Duration(seconds: 30));
        expect(env.state.upNext, UpNext.none);
        expect(env.state.videoId, first);
      });
    });

    test('the countdown carries on after the file ends', () {
      fakeAsync((async) {
        final env = series(async);
        env.engine.emitReady(duration: length, at: last5s);
        env.flush(const Duration(seconds: 4));
        env.engine.emitPosition(length);
        env.engine.emitCompleted();
        expect(env.state.phase, PlayerPhase.ended);
        expect(env.state.upNext, UpNext.countdown);
        env.flush(const Duration(seconds: 6));
        expect(env.state.videoId, env.state.episodes[1].id);
      });
    });

    test('after 3 automatic episodes it pauses and asks', () {
      fakeAsync((async) {
        final env = series(async);
        void playToEnd() {
          env.engine.emitReady(duration: length, at: last5s);
          env.flush(upNextCountdown);
        }

        for (var i = 1; i <= autoEpisodesBeforeAsking; i++) {
          playToEnd();
          expect(env.state.videoId, env.state.episodes[i].id);
        }
        playToEnd();
        expect(env.state.upNext, UpNext.stillWatching);
        expect(env.engine.isPlaying, isFalse);
        expect(env.state.videoId, env.state.episodes[3].id);

        env.controller.playNext();
        env.flush();
        expect(env.state.videoId, env.state.episodes[4].id);
        expect(env.state.upNext, UpNext.none);
        expect(env.engine.opened.last.play, isTrue);
      });
    });

    test('intros skipped by themselves are no input: it still asks', () {
      fakeAsync((async) {
        final env = series(
          async,
          prefs: {PreferenceKeys.skipIntros: 1},
          routes: [
            F.path('allVideoInfo/', {
              ...fixture('video_info_movie')! as Map<String, Object?>,
              'introSkipping': [
                {'start': '60', 'end': '90', 'control_level': '3'},
              ],
            }),
          ],
        );
        for (var i = 1; i <= autoEpisodesBeforeAsking + 1; i++) {
          env.engine.emitReady(
            duration: length,
            at: const Duration(minutes: 1),
          );
          env.flush();
          expect(env.engine.seeks, hasLength(i));
          env.engine.emitPosition(last5s);
          env.flush(upNextCountdown);
        }
        expect(env.state.upNext, UpNext.stillWatching);
      });
    });

    test('any input starts the count again', () {
      fakeAsync((async) {
        final env = series(async);
        for (var i = 1; i <= 4; i++) {
          env.engine.emitReady(duration: length, at: last5s);
          if (i == 3) env.controller.noteActivity();
          env.flush(upNextCountdown);
          expect(env.state.videoId, env.state.episodes[i].id);
        }
      });
    });

    test('nothing comes after the last episode, or after a movie', () {
      fakeAsync((async) {
        final env = series(async);
        final last = env.state.episodes.last;
        env.controller.playEpisode(last);
        env.flush();
        env.engine.emitReady(duration: length, at: last5s);
        env.flush(const Duration(seconds: 30));
        expect(env.state.upNext, UpNext.none);
        expect(env.state.videoId, last.id);

        final movie = start(async);
        movie.engine.emitReady(duration: length, at: last5s);
        expect(movie.state.upNext, UpNext.none);
      });
    });
  });
  group('Skip intro (PLAYER.md §7.5)', () {
    /// The fixture movie with a cold open (0–12 s) and an intro (230–291 s).
    Env twoIntros(FakeAsync async, {bool auto = false}) => start(
      async,
      prefs: {if (auto) PreferenceKeys.skipIntros: 1},
      routes: [
        F.path('allVideoInfo/', {
          ...fixture('video_info_movie')! as Map<String, Object?>,
          'introSkipping': [
            {'start': '0', 'end': '11.9', 'control_level': '3'},
            {'start': '230', 'end': '291', 'control_level': '3'},
          ],
        }),
      ],
    );

    test('each range gets its own button, pinned for 8 s', () {
      fakeAsync((async) {
        final env = twoIntros(async);
        env.engine.emitReady(at: const Duration(seconds: 1));
        final cold = env.state.intro!;
        expect(cold.end, const Duration(milliseconds: 11900));
        expect(env.state.introPinned, isTrue);

        env.engine.emitPosition(const Duration(seconds: 20));
        expect(env.state.intro, isNull);

        env.engine.emitPosition(const Duration(seconds: 231));
        expect(env.state.intro!.start, const Duration(seconds: 230));
        expect(env.state.introPinned, isTrue);
        env.flush(PlayerController.introPinnedFor);
        expect(env.state.introPinned, isFalse);
        expect(env.state.intro, isNotNull);

        // Back into the first range: the button shows with the controls only.
        env.engine.emitPosition(const Duration(seconds: 2));
        expect(env.state.intro, cold);
        expect(env.state.introPinned, isFalse);
      });
    });

    test('Skip intro jumps to the end of the range', () {
      fakeAsync((async) {
        final env = twoIntros(async);
        env.engine.emitReady(at: const Duration(seconds: 240));
        env.controller.skipIntro();
        env.flush();
        expect(env.engine.seeks.last, const Duration(seconds: 291));
        expect(env.state.intro, isNull);
      });
    });

    test('Skip intro lands exactly, however long the intro', () {
      fakeAsync((async) {
        final env = twoIntros(async);
        env.engine.emitReady(at: const Duration(seconds: 230));
        env.controller.skipIntro();
        env.flush();
        expect(env.engine.seeks.last, const Duration(seconds: 291));
        expect(env.engine.lastSeekExact, isTrue);
      });
    });

    group('by itself (Settings)', () {
      const coldEnd = Duration(milliseconds: 11900);
      const introEnd = Duration(seconds: 291);

      test('each range skips once, exactly, and shows no button', () {
        fakeAsync((async) {
          final env = twoIntros(async, auto: true);
          // The one at the start is never loaded: the file opens after it,
          // and the engine's first 0:00 isn't the user going back.
          expect(env.engine.opened.single.start, coldEnd);
          env.engine
            ..emitReady(at: Duration.zero)
            ..emitPosition(coldEnd);
          expect(env.state.intro, isNull);

          env.engine.emitPosition(const Duration(seconds: 229));
          env.flush();
          expect(env.engine.seeks, isEmpty);
          env.engine.emitPosition(const Duration(seconds: 230));
          env.flush();
          expect(env.engine.seeks, [introEnd]);
          expect(env.engine.lastSeekExact, isTrue);
          expect(env.state.intro, isNull);

          // The engine still reports the old place, or lands a frame short.
          for (final ms in [230400, 290980, 291020]) {
            env.engine.emitPosition(Duration(milliseconds: ms));
            env.flush();
          }
          expect(env.engine.seeks, hasLength(1));
        });
      });

      test('going back into it plays it; from before it, it skips again', () {
        fakeAsync((async) {
          final env = twoIntros(async, auto: true);
          env.engine.emitReady(at: const Duration(seconds: 300));
          env.controller.seek(const Duration(seconds: 240));
          env.flush();
          env.engine.emitPosition(const Duration(seconds: 241));
          env.flush();
          expect(env.engine.seeks, [const Duration(seconds: 240)]);
          expect(env.state.intro, isNotNull, reason: 'the button is there');

          env.controller.seek(const Duration(seconds: 200));
          env.flush();
          env.engine.emitPosition(const Duration(seconds: 231));
          env.flush();
          expect(env.engine.seeks.last, introEnd);
        });
      });

      test('a jump forward into it goes straight to its end', () {
        fakeAsync((async) {
          final env = twoIntros(async, auto: true);
          env.engine.emitReady(at: const Duration(seconds: 200));
          final shown = <SkipRange?>[];
          env.c.listen(
            playerControllerProvider(env.request).select((s) => s.intro),
            (_, intro) => shown.add(intro),
          );
          env.controller.seekBy(const Duration(seconds: 40));
          env.flush();
          expect(env.engine.seeks, [introEnd]);
          expect(env.engine.lastSeekExact, isTrue);
          expect(shown, isEmpty, reason: 'the button never flashes');
        });
      });

      test('Start over skips the one at the start', () {
        fakeAsync((async) {
          final env = twoIntros(async, auto: true);
          env.engine.emitReady(at: const Duration(minutes: 10));
          env.controller.startOver();
          env.flush();
          expect(env.engine.seeks, [coldEnd]);
        });
      });

      test('trying again after a failure keeps the one being watched', () {
        fakeAsync((async) {
          final env = twoIntros(async, auto: true);
          env.engine.emitReady(at: const Duration(seconds: 300));
          env.controller.seek(const Duration(seconds: 240));
          env.flush();
          env.engine.emitPosition(const Duration(seconds: 241));
          env.controller.retry();
          env.flush();
          expect(env.engine.opened.last.start, const Duration(seconds: 241));
          env.engine.emitReady();
          env.flush();
          expect(env.engine.seeks, [const Duration(seconds: 240)]);
        });
      });

      test('a short one at the start is skipped once the file is open', () {
        fakeAsync((async) {
          final env = start(
            async,
            prefs: {PreferenceKeys.skipIntros: 1},
            routes: [
              F.path('allVideoInfo/', {
                ...fixture('video_info_movie')! as Map<String, Object?>,
                'introSkipping': [
                  {'start': '0', 'end': '6', 'control_level': '3'},
                ],
              }),
            ],
          );
          expect(env.engine.opened.single.start, Duration.zero);
          env.engine.emitReady(at: Duration.zero);
          env.flush();
          expect(env.engine.seeks, [const Duration(seconds: 6)]);
          expect(env.state.intro, isNull);
        });
      });

      test('one that runs to the end of the file is only offered', () {
        fakeAsync((async) {
          final env = twoIntros(async, auto: true);
          env.engine.emitReady(
            duration: const Duration(seconds: 293),
            at: const Duration(seconds: 231),
          );
          env.flush();
          expect(env.engine.seeks, isEmpty);
          expect(env.state.intro, isNotNull);
        });
      });
    });

    test('nothing shows on a title without intro ranges', () {
      fakeAsync((async) {
        final env = start(
          async,
          routes: [F.fixtureAt('allVideoInfo/', 'video_info_special')],
        );
        env.engine.emitReady(at: const Duration(seconds: 5));
        expect(env.state.intro, isNull);
        env.controller.skipIntro();
        env.flush();
        expect(env.engine.seeks, isEmpty);
      });
    });
  });
  test('jumps are exact up to 60 s and to the very end; longer ones may land '
      'on a keyframe', () {
    fakeAsync((async) {
      final env = start(async);
      void at(Duration from, void Function() jump, {required bool exact}) {
        env.engine.emitReady(at: from, duration: const Duration(hours: 2));
        jump();
        env.flush();
        expect(env.engine.lastSeekExact, exact);
      }

      const middle = Duration(hours: 1);
      for (final seconds in [10, -10, 30, 60, -60]) {
        at(
          middle,
          () => env.controller.seekBy(Duration(seconds: seconds)),
          exact: true,
        );
      }
      at(
        middle,
        () => env.controller.seek(middle + const Duration(seconds: 61)),
        exact: false,
      );
      at(middle, () => env.controller.seekToTenth(1), exact: false);
      at(
        middle,
        () => env.controller.seek(const Duration(hours: 2)),
        exact: true,
      );
    });
  });

  group('desktop controls (PLAYER.md §9.2)', () {
    test('the volume is saved and comes back next time', () {
      fakeAsync((async) {
        final env = start(async, prefs: {PreferenceKeys.playerVolume: 40});
        expect(env.state.volume, 40);
        env.controller.changeVolume(-5);
        env.flush();
        expect(env.engine.volume, 35);
        final store = env.c.read(preferenceStoreProvider).requireValue;
        expect(store.getInt(PreferenceKeys.playerVolume), 35);
        env.controller.changeVolume(200);
        env.flush();
        expect(env.state.volume, 100);
      });
    });

    test('mute keeps the volume; a key up from mute starts at 0', () {
      fakeAsync((async) {
        final env = start(async, prefs: {PreferenceKeys.playerVolume: 60});
        env.controller.toggleMute();
        env.flush();
        expect(env.state.muted, isTrue);
        expect(env.engine.volume, 0);
        env.controller.toggleMute();
        env.flush();
        expect(env.engine.volume, 60);

        env.controller.toggleMute();
        env.controller.changeVolume(5);
        env.flush();
        expect(env.state.muted, isFalse);
        expect(env.engine.volume, 5);
      });
    });

    test('C cycles the subtitles, 0-9 jump to tenths', () {
      fakeAsync((async) {
        final env = start(async);
        env.engine.emitReady(duration: const Duration(minutes: 100));
        final options = env.state.subtitles;
        final at = options.indexOf(env.state.subtitle);
        env.controller.nextSubtitle();
        env.flush();
        expect(env.state.subtitle, options[(at + 1) % options.length]);

        env.controller.seekToTenth(3);
        env.flush();
        expect(env.engine.seeks.last, const Duration(minutes: 30));
        env.controller.seekToTenth(0);
        env.flush();
        expect(env.engine.seeks.last, Duration.zero);
      });
    });
  });
}

/// A CDN whose node lookups answer only when the test completes them.
class _HeldProbes extends FakeApiClient {
  _HeldProbes(super.routes);

  final held = <Completer<StreamProbe>>[];

  @override
  Future<StreamProbe> probeStream(String url, {String? ifMatch}) {
    probes.add((url, ifMatch));
    final probe = Completer<StreamProbe>();
    held.add(probe);
    return probe.future;
  }
}
