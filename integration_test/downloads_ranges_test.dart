// Downloads in 4 ranges (docs/DOWNLOADS.md §13.10, F3): the real
// DownloadsRepository and background_downloader with our patches, on Linux.
//
// The live CDN, Friends S1E1 at 1080p (709,533,626 bytes, 32 MiB parts and
// md5chksum):
//  1. on one connection, then in 4 ranges, three times. One connection
//     usually gets about 4 MB/s, but the node sometimes gives it 12 MB/s
//     for minutes, more than a quarter of the line (docs/DOWNLOADS.md
//     §13.11). So: in each pair whose one connection ran at the usual rate
//     (7 MB/s or less) the ranges are at least 3x faster; with no such pair
//     the test fails and asks for a rerun. A burst can reach what the device
//     itself can take (the TV: 11-12 MB/s, its own ceiling, §13.15), where
//     no split helps and the join costs a little: there the ranges must be
//     at least 0.8x as fast.
//     Every file verifies (F2); a fresh URL on one node for the parent's
//     run and every range's (rule 16; the engine's "onAuth" log, which its
//     isolates send in debug builds).
// The local stand-in (tool/cdn_stand_in.py), its 32 MiB file:
//  2. one parent and its 4 ranges run at once under the holding queue
//     (rule 11: one download at a time), each with If-Match; while it runs
//     the ranges are hidden files beside the destination, never in the
//     temporary folder; joined by appending, the file verifies, and nothing
//     else is left.
//  3. two downloads queued at once: the second waits until the first is
//     done (rule 11), then runs in its own 4 ranges; both verify.
//
//   tool/cdn_stand_in.py &
//   d=$(mktemp -d); XDG_DATA_HOME=$d/data XDG_CACHE_HOME=$d/cache \
//     XDG_STATE_HOME=$d/state TMPDIR=$d/tmp \
//     fvm flutter test integration_test/downloads_ranges_test.dart -d linux
//
// About 4.3 GB from the CDN, ~15 minutes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/downloads/background_file_downloader.dart';
import 'package:cinemakom/core/downloads/downloader.dart';
import 'package:cinemakom/core/network/api_client.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/cdn.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:cinemakom/data/repositories/media_repository.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:logging/logging.dart';

const standIn = 'http://127.0.0.1:8790';
const standInId = 'standin-ranges';

class _Media extends MediaRepository {
  _Media(super.api);

  @override
  Future<List<VideoSource>> streams(String id, {bool fresh = false}) async =>
      id.startsWith('standin-')
      ? [VideoSource(url: '$standIn/v/$id.mp4?k=1', resolution: '240p')]
      : super.streams(id, fresh: fresh);

  @override
  Future<List<SubtitleTrack>> subtitles(String id) async =>
      id.startsWith('standin-') ? const [] : super.subtitles(id);
}

class _Api extends ApiClient {
  _Api(this._local);

  final ApiClient _local;

  @override
  Future<StreamProbe> probeStream(String url, {String? ifMatch}) =>
      url.startsWith('http://127.0.0.1')
      ? _local.probeStream(url, ifMatch: ifMatch)
      : super.probeStream(url, ifMatch: ifMatch);
}

Future<Object?> _get(String url) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(Uri.parse(url))).close();
    return jsonDecode(await response.transform(utf8.decoder).join());
  } finally {
    client.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late ApiClient api;
  // One engine per process (its update stream takes one listener): every
  // case shares it and sets its ranges.
  final engine = BackgroundFileDownloader();

  final engineLog = <String>[];
  setUpAll(() async {
    Logger.root.level = Level.ALL;
    Logger.root.onRecord.listen((r) {
      if (r.message.startsWith('onAuth ')) engineLog.add(r.message);
    });
    dir = Directory.systemTemp.createTempSync('cinemakom-ranges');
    final meta = await _get('$standIn/_meta') as Map<String, Object?>;
    api = _Api(ApiClient(nodes: [for (final n in meta['nodes'] as List) '$n']));
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// A repository on an engine of [chunks] ranges, and its store.
  Future<(DownloadsRepository, MemoryDownloadStore, BackgroundFileDownloader)>
  repoWith(int chunks) async {
    final store = MemoryDownloadStore();
    await engine.setChunks(chunks);
    final repo = DownloadsRepository(
      store: store,
      downloader: engine,
      media: _Media(api),
      api: api,
      root: () async => (baseDirectory: 'root', directory: dir.path),
      styledSubtitles: false,
    );
    await repo.start(
      const DownloadNotices(
        running: 'Downloading',
        complete: 'Downloaded',
        failed: 'Stopped',
        paused: 'Paused',
      ),
    );
    return (repo, store, engine);
  }

  Future<(Download, Duration)> settled(
    MemoryDownloadStore store,
    String id, {
    FutureOr<void> Function()? meanwhile,
  }) async {
    final watch = Stopwatch()..start();
    while (true) {
      final d = await store.get(id);
      if (d != null &&
          (d.status == DownloadStatus.complete ||
              d.status == DownloadStatus.failed)) {
        return (d, watch.elapsed);
      }
      await meanwhile?.call();
      if (watch.elapsed > const Duration(minutes: 15)) {
        fail('$id still ${d?.status}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  MediaItem item(String id) => MediaItem(
    id: id,
    title: LocalizedText(en: 'Ranges $id'),
    kind: VideoKind.movies,
  );

  test('1. live: 4 ranges are at least 3x faster than one connection, and '
      'both verify', () async {
    const id = '4328';
    final source = (await MediaRepository(
      ApiClient(),
    ).streams(id, fresh: true)).firstWhere((s) => s.label == '1080p');

    final times = <Duration>[];
    for (final chunks in [1, 4, 1, 4, 1, 4]) {
      final (repo, store, engine) = await repoWith(chunks);
      final before = EventLog.instance.recent.length;
      engineLog.clear();
      await repo.download(item(id), source: source);
      final (d, took) = await settled(store, id);
      expect(d.status, DownloadStatus.complete, reason: d.problemDetail);
      expect(d.checked, DownloadCheck.verified);
      times.add(took);
      final lines = EventLog.instance.recent
          .skip(before)
          .map((e) => e.message)
          .toList();
      final refreshed = [...engineLog];
      final checked = lines.lastWhere((m) => m.contains('checking ->'));
      debugPrint(
        '[ranges] $chunks: ${took.inMilliseconds / 1000} s, '
        '${(d.totalBytes! / took.inMilliseconds / 1000).toStringAsFixed(1)} '
        'MB/s; ${refreshed.length} refreshes; $checked',
      );
      debugPrint('[ranges] $chunks: ${refreshed.join('; ')}');
      // The engine's onAuth trace comes from the desktop engine's isolates
      // only; on Android the refresh runs in a native-started isolate
      if (!Platform.isAndroid) {
        final ranges = refreshed.where((m) => m.contains(' (chunk): '));
        final own = refreshed.where((m) => m.startsWith('onAuth $id ('));
        expect(own, isNotEmpty, reason: 'the download\'s own run');
        expect(ranges, hasLength(chunks == 4 ? greaterThanOrEqualTo(4) : 0));
        final hosts = {
          for (final m in refreshed)
            RegExp(r'a URL at (\S+)').firstMatch(m)?[1],
        };
        expect(hosts, hasLength(1), reason: 'every run on one node');
        expect(hosts.single, startsWith('cndw'));
      }
      File(
        await engine.pathOf(FileSpot(d.baseDirectory, d.directory, d.fileName)),
      ).deleteSync();
      await repo.delete(id);
      repo.dispose();
    }
    const size = 709533626;
    var usual = 0;
    for (var i = 0; i < times.length; i += 2) {
      final one = times[i], four = times[i + 1];
      final oneRate = size / one.inMilliseconds / 1000;
      final speedup = one.inMilliseconds / four.inMilliseconds;
      final atUsualRate = oneRate <= 7;
      debugPrint(
        '[ranges] pair ${i ~/ 2 + 1}: one connection ${one.inSeconds} s '
        '(${oneRate.toStringAsFixed(1)} MB/s), 4 ranges ${four.inSeconds} s: '
        '${speedup.toStringAsFixed(1)}x'
        '${atUsualRate ? '' : ' (one connection above the usual rate)'}',
      );
      // A burst at the device's ceiling: the ranges only pay for the join
      expect(speedup, greaterThanOrEqualTo(0.8), reason: 'pair ${i ~/ 2 + 1}');
      if (atUsualRate) {
        usual++;
        expect(speedup, greaterThanOrEqualTo(3), reason: 'pair ${i ~/ 2 + 1}');
      }
    }
    expect(
      usual,
      greaterThan(0),
      reason:
          'one connection ran above 7 MB/s in every pair: the 3x can\'t be '
          'judged this time, run it again',
    );
  }, timeout: const Timeout(Duration(minutes: 60)));

  test('2. stand-in: one parent and 4 ranges at once, beside the file, '
      'joined by appending', () async {
    await _get('$standIn/_reset');
    final meta = await _get('$standIn/_meta') as Map<String, Object?>;
    final (repo, store, engine) = await repoWith(4);
    addTearDown(repo.dispose);
    final source = VideoSource(
      // The last range (from 24 MiB) at a quarter of the others' speed:
      // the first three wait as chunk files for ~12 s before the join.
      url:
          '$standIn/v/$standInId.mp4?k=1&rate=2000000'
          '&slowFrom=25165824&slowRate=500000',
      resolution: '240p',
    );
    await repo.download(item(standInId), source: source);
    final seen = <String>{};
    final tmp = Directory.systemTemp.path;
    final tmpSeen = <String>{};
    final (d, _) = await settled(
      store,
      standInId,
      meanwhile: () {
        for (final f in dir.listSync(recursive: true)) {
          if (f is File) seen.add(f.path);
        }
        for (final f in Directory(tmp).listSync()) {
          if (f.path.contains('chunk')) tmpSeen.add(f.path);
        }
      },
    );
    expect(d.status, DownloadStatus.complete, reason: d.problemDetail);
    expect(d.checked, DownloadCheck.verified);
    final file = File(
      await engine.pathOf(FileSpot(d.baseDirectory, d.directory, d.fileName)),
    );
    expect(file.lengthSync(), meta['size']);

    // The four ranges, each with If-Match, all at once.
    final ranges = [
      for (final e in await _get('$standIn/_log') as List)
        if ((e as Map)['method'] == 'GET' &&
            '${e['at']}'.startsWith('node') &&
            e['range'] != 'bytes=0-0')
          e,
    ];
    debugPrint('[ranges] 2 ranges: ${[for (final r in ranges) r['range']]}');
    expect(ranges, hasLength(4));
    for (final r in ranges) {
      expect(r['ifMatch'], meta['etag']);
    }
    final starts = [for (final r in ranges) r['t'] as num];
    expect(
      starts.reduce((a, b) => a > b ? a : b) -
          starts.reduce((a, b) => a < b ? a : b),
      lessThan(2),
      reason: 'all four started together',
    );
    // Beside the file while it ran, hidden; never in the temporary folder;
    // nothing left but the file.
    final chunkFiles = seen.where((n) => n.contains('.chunk')).toSet();
    debugPrint('[ranges] 2 seen: ${seen.toList()..sort()}');
    expect(chunkFiles, hasLength(greaterThanOrEqualTo(3)));
    for (final f in chunkFiles) {
      expect(File(f).parent.path, file.parent.path);
      expect(File(f).uri.pathSegments.last, startsWith('.${d.fileName}.'));
      // Patch J: the video's own extension last, or Android refuses it in
      // Movies/ (docs/DOWNLOADS.md §13.16)
      expect(f, endsWith('.chunk.mp4'));
    }
    expect(tmpSeen, isEmpty);
    final left = [
      for (final f in dir.listSync(recursive: true))
        if (f is File) f.uri.pathSegments.last,
    ];
    expect(left.where((n) => n.contains('.chunk')), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('3. stand-in: two downloads queued, one at a time', () async {
    await _get('$standIn/_reset');
    final (repo, store, _) = await repoWith(4);
    addTearDown(repo.dispose);
    const a = 'standin-one', b = 'standin-two';
    for (final id in [a, b]) {
      await repo.download(
        item(id),
        source: VideoSource(
          url: '$standIn/v/$id.mp4?k=1&rate=2000000',
          resolution: '240p',
        ),
      );
    }
    var both = 0;
    DateTime? aDone, bStarted;
    final (d, _) = await settled(
      store,
      b,
      meanwhile: () async {
        final da = await store.get(a), db = await store.get(b);
        if (da?.status == DownloadStatus.running &&
            db?.status == DownloadStatus.running) {
          both++;
        }
        if (aDone == null &&
            (da?.status == DownloadStatus.checking ||
                da?.status == DownloadStatus.complete)) {
          aDone = DateTime.now();
        }
        if (bStarted == null && db?.status == DownloadStatus.running) {
          bStarted = DateTime.now();
        }
      },
    );
    final first = (await store.get(a))!;
    expect(first.checked, DownloadCheck.verified);
    expect(d.checked, DownloadCheck.verified);
    expect(both, 0, reason: 'never two at once');
    expect(aDone, isNotNull);
    expect(bStarted, isNotNull);
    expect(bStarted!.isBefore(aDone!), isFalse);
    // Each in its own 4 ranges, the second's after the first's.
    final log = [for (final e in await _get('$standIn/_log') as List) e as Map];
    List<Map> rangesOf(String id) => [
      for (final e in log)
        if (e['method'] == 'GET' &&
            '${e['at']}'.startsWith('node') &&
            '${e['path']}'.contains(id) &&
            e['range'] != 'bytes=0-0')
          e,
    ];
    final ra = rangesOf(a), rb = rangesOf(b);
    expect(ra, hasLength(4));
    expect(rb, hasLength(4));
    final aEnd = ra.map((e) => e['t'] as num).reduce((x, y) => x > y ? x : y);
    final bStart = rb.map((e) => e['t'] as num).reduce((x, y) => x < y ? x : y);
    // A range of the first takes ~4 s (8 MiB at 2 MB/s).
    expect(bStart - aEnd, greaterThan(3));
    debugPrint(
      '[ranges] 3: the second\'s ranges began ${bStart - aEnd} s after the '
      'first\'s last range began',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
