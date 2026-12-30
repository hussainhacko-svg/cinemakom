// Downloads in ranges on iOS and iPadOS (docs/DOWNLOADS.md §13.58, patch AN):
// the real engine, URLSession's background session, against the local
// stand-in (tool/cdn_stand_in.py, its 32 MiB file). tool/ios_ranges_test.sh
// builds this once for a simulator of its own and runs every phase, the
// kills among them (on a device: --dart-define=IOS_RANGES=<phase>):
//
//  suite:    a download in 4 ranges at once, each with If-Match; a Pause and
//            a Resume that ask only for the missing bytes, from a new URL; a
//            Pause before the first answer; two downloads one after the
//            other, and one resumed behind another; a cut connection; every
//            node down, then a Resume from the bytes saved; a changed file;
//            a cancel that leaves nothing.
//  start:    starts a download and waits to be killed.
//  continue: the app again: it finishes by itself, from its bytes.
//  speed:    the live CDN, 1, 4 and 6 ranges, IOS_RANGES_SECONDS each.
import 'dart:convert';
import 'dart:io';

import 'package:cinemakom/core/downloads/background_file_downloader.dart';
import 'package:cinemakom/core/downloads/downloader.dart';
import 'package:cinemakom/core/network/api_client.dart';
import 'package:cinemakom/core/storage/database.dart';
import 'package:cinemakom/data/models/download.dart';
import 'package:cinemakom/data/models/localized_text.dart';
import 'package:cinemakom/data/models/media_item.dart';
import 'package:cinemakom/data/models/playback_models.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/data/repositories/download_store.dart';
import 'package:cinemakom/data/repositories/downloads_repository.dart';
import 'package:cinemakom/data/repositories/media_repository.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

const standIn = 'http://127.0.0.1:8790';
var phase = const String.fromEnvironment('IOS_RANGES', defaultValue: 'suite');
const folder = 'RangesTest';

final engine = _Engine(chunks: 4, retries: 3);

/// Without iOS's notification prompt, which nobody answers here.
class _Engine extends BackgroundFileDownloader {
  _Engine({required super.chunks, required super.retries});

  @override
  Future<void> askToNotify() async {}
}

final seen = <DownloaderEvent>[];

Future<dynamic> ask(String path) async {
  final client = HttpClient();
  try {
    final answer = await (await client.getUrl(Uri.parse('$standIn$path')))
        .close();
    return jsonDecode(await utf8.decodeStream(answer));
  } finally {
    client.close();
  }
}

/// The ranges the nodes were asked for (not the probes' one byte).
Future<List<Map<String, dynamic>>> ranges(String id) async => [
  for (final e in (await ask('/_log') as List).cast<Map<String, dynamic>>())
    if ('${e['path']}'.contains(id) && e['range'] != 'bytes=0-0') e,
];

FileSpot spot(String id) =>
    FileSpot('applicationDocuments', '$folder/$id', '$id.mp4');

Future<Directory> dirOf(String id) async =>
    File(await engine.pathOf(spot(id))).parent;

Future<DownloadJob> job(
  String id, {
  int rate = 4000000,
  int? count,
  String node = 'http://127.0.0.1:8791',
}) async => DownloadJob(
  taskId: id,
  url: '$node/v/$id.mp4?rate=$rate',
  headers: {'If-Match': (await ask('/_meta'))['etag'] as String},
  spot: spot(id),
  displayName: id,
  ranges: count,
);

double fraction(String id) =>
    seen
        .whereType<DownloaderProgress>()
        .where((e) => e.taskId == id)
        .lastOrNull
        ?.fraction ??
    0;

DownloaderStatus? status(String id) =>
    seen.whereType<DownloaderStatus>().where((e) => e.taskId == id).lastOrNull;

Future<void> until(String what, bool Function() ok, {int seconds = 40}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out: $what; last: $seen');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> untilState(String id, DownloaderState state, {int seconds = 40}) =>
    until(
      '$id $state (is ${status(id)?.state} ${status(id)?.detail})',
      () => status(id)?.state == state,
      seconds: seconds,
    );

/// The file is the server's, byte for byte, and nothing else is there.
Future<void> verify(String id) async {
  final file = File(await engine.pathOf(spot(id)));
  expect(
    '${await md5.bind(file.openRead()).first}',
    (await ask('/_meta'))['md5'],
  );
  expect(
    [for (final f in file.parent.listSync()) f.uri.pathSegments.last],
    ['$id.mp4'],
  );
}

class _Media extends MediaRepository {
  _Media(super.api);

  @override
  Future<List<VideoSource>> streams(String id, {bool fresh = false}) async => [
    VideoSource(
      url: '$standIn/v/$id.mp4?rate=8000000&slowFrom=25165824&slowRate=400000',
      resolution: '1080p',
    ),
  ];

  @override
  Future<List<SubtitleTrack>> subtitles(String id) async => const [];
}

Future<(DownloadsRepository, DownloadStore)> openRepository() async {
  final meta = await ask('/_meta') as Map<String, dynamic>;
  final api = ApiClient(nodes: [for (final n in meta['nodes'] as List) '$n']);
  final store = DriftDownloadStore(AppDatabase());
  final repo = DownloadsRepository(
    store: store,
    downloader: engine,
    media: _Media(api),
    api: api,
    root: () => platformDownloadRoot(null),
    styledSubtitles: true,
  );
  await repo.start(
    const DownloadNotices(
      running: 'Downloading',
      complete: 'Downloaded',
      failed: 'Stopped',
      paused: 'Paused',
    ),
  );
  return (repo, store);
}

/// Nothing left of an earlier run's download.
Future<void> fresh() async {
  await ask('/_reset');
  await engine.cancel('killed');
  await Future<void>.delayed(const Duration(seconds: 1));
  final dir = await dirOf('killed');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  seen.clear();
}

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // the script's choice (Dart has no environment on iOS)
  final documents = await getApplicationDocumentsDirectory();
  final choice = File('${documents.path}/ios_ranges_phase');
  if (choice.existsSync()) phase = choice.readAsStringSync().trim();

  setUpAll(() async {
    engine.events.listen(seen.add);
    await engine.start();
  });

  void scenario(String name, String when, Future<void> Function(String) body) {
    if (phase != when) return;
    testWidgets(name, (tester) async {
      await tester.runAsync(() async {
        if (when == 'suite') await ask('/_reset');
        await body('$when-${name.hashCode.toUnsigned(20)}');
      });
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  scenario('4 ranges at once, with If-Match', 'suite', (id) async {
    final started = DateTime.now();
    expect(await engine.enqueue(await job(id)), isTrue);
    await untilState(id, DownloaderState.complete);
    final took = DateTime.now().difference(started);
    await verify(id);
    final asked = await ranges(id);
    expect(asked, hasLength(4));
    expect(asked.every((e) => e['ifMatch'] != null), isTrue);
    // one connection would need 8.4 s at 4 MB/s
    expect(took.inMilliseconds, lessThan(6500));
  });

  scenario('6 ranges when the job says so', 'suite', (id) async {
    await engine.enqueue(await job(id, count: 6));
    await untilState(id, DownloaderState.complete);
    await verify(id);
    expect(await ranges(id), hasLength(6));
  });

  scenario('a pause, then a resume from a new URL', 'suite', (id) async {
    await engine.enqueue(await job(id));
    await until('40%', () => fraction(id) > .4);
    expect(await engine.pause(id), isTrue);
    await untilState(id, DownloaderState.paused, seconds: 1);
    final before = (await ranges(id)).length;
    await ask('/_node?i=0&up=0'); // the old URL no longer works
    final next = await job(id, node: 'http://127.0.0.1:8792');
    expect(await engine.resume(id, next.url), isTrue);
    await untilState(id, DownloaderState.complete);
    await verify(id);
    final asked = (await ranges(id)).skip(before).toList();
    final bytes = asked.fold<int>(
      0,
      (n, e) => n + (e['end'] as int) - (e['start'] as int) + 1,
    );
    expect(asked.every((e) => e['at'] == 'node1'), isTrue);
    expect(bytes, lessThan((32 << 20) * .65));
  });

  scenario('a pause before the first answer', 'suite', (id) async {
    await engine.enqueue(await job(id));
    expect(await engine.pause(id), isTrue);
    await untilState(id, DownloaderState.paused);
    expect(await engine.resume(id, null), isTrue);
    await untilState(id, DownloaderState.complete);
    await verify(id);
  });

  scenario('one download at a time, a resumed one too', 'suite', (id) async {
    final (a, b) = ('$id-a', '$id-b');
    await engine.enqueue(await job(a));
    await until('$a 20%', () => fraction(a) > .2);
    expect(await engine.pause(a), isTrue);
    await engine.enqueue(await job(b));
    await until('$b runs', () => fraction(b) > 0);
    final before = (await ranges(a)).length;
    expect(await engine.resume(a, null), isTrue);
    await untilState(b, DownloaderState.complete);
    await untilState(a, DownloaderState.complete);
    await verify(a);
    await verify(b);
    expect((await ranges(a)).length, greaterThan(before));
    // no byte of a's second run was asked for before b's last range
    final log = (await ask('/_log') as List).cast<Map<String, dynamic>>();
    final lastB = log.lastIndexWhere((e) => '${e['path']}'.contains(b));
    final resumedA = [
      for (final (i, e) in log.indexed)
        if ('${e['path']}'.contains(a) && e['range'] != 'bytes=0-0') i,
    ][before];
    expect(resumedA, greaterThan(lastB));
  });

  scenario('a cut connection goes on', 'suite', (id) async {
    await ask('/_cut?after=2000000&count=2');
    await engine.enqueue(await job(id));
    await untilState(id, DownloaderState.complete, seconds: 60);
    await verify(id);
  });

  scenario('nodes down mid-way, then a resume', 'suite', (id) async {
    // cut, and its node goes down: the other ranges end, this one gets 503
    await ask('/_cut?after=2000000&then=down');
    await engine.enqueue(await job(id));
    await untilState(id, DownloaderState.failed, seconds: 60);
    expect(status(id)?.httpCode, 503);
    expect(await engine.canResume(id), isTrue);
    final before = (await ranges(id)).length;
    final next = await job(id, node: 'http://127.0.0.1:8792');
    expect(await engine.resume(id, next.url), isTrue);
    await untilState(id, DownloaderState.complete);
    await verify(id);
    final asked = (await ranges(id)).skip(before);
    // iOS retried the cut range itself, and dropped its bytes on the 503;
    // the other three kept theirs
    expect(
      asked.where((e) => (e['start'] as int) % (8 << 20) == 0),
      hasLength(1),
    );
  });

  scenario('a changed file fails with 412', 'suite', (id) async {
    final old = await job(id);
    await ask('/_change');
    await engine.enqueue(old);
    await untilState(id, DownloaderState.failed);
    expect(status(id)?.httpCode, 412);
  });

  scenario('a cancel leaves nothing', 'suite', (id) async {
    await engine.enqueue(await job(id));
    await until('40%', () => fraction(id) > .4);
    await engine.cancel(id);
    await untilState(id, DownloaderState.canceled);
    await Future<void>.delayed(const Duration(seconds: 1));
    final dir = await dirOf(id);
    expect(dir.existsSync() ? dir.listSync() : const [], isEmpty);
  });

  scenario('starts, to be killed', 'start', (_) async {
    await fresh();
    await engine.enqueue(await job('killed', rate: 1000000));
    await until('40%', () => fraction('killed') > .4);
    debugPrint('KILL ME');
    await Future<void>.delayed(const Duration(minutes: 1));
  });

  // Killed soon after the start, before the list of ranges is saved again:
  // a range that fails while the app is away, or after, must still be heard
  scenario('starts, to be killed before a node goes down', 'startdown', (
    _,
  ) async {
    await fresh();
    // 14 s after the start: the app is back, and has seen the range live
    await ask('/_cut?after=7000000&then=down');
    await engine.enqueue(await job('killed', rate: 500000));
    await until('5%', () => fraction('killed') > .05);
    debugPrint('KILL ME');
    await Future<void>.delayed(const Duration(minutes: 1));
  });

  scenario('a failure after the kill is said', 'continuedown', (_) async {
    // iOS may have started the app for it already: the record has it then
    KnownTask? known;
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (known?.state != DownloaderState.failed) {
      expect(DateTime.now().isBefore(end), isTrue, reason: '${known?.state}');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      known = (await engine.known())['killed'];
    }
    expect(known?.failure?.httpCode, 503);
    expect(await engine.canResume('killed'), isTrue);
    final next = await job('killed', node: 'http://127.0.0.1:8792');
    expect(await engine.resume('killed', next.url), isTrue);
    await untilState('killed', DownloaderState.complete);
    await verify('killed');
  });

  // A resumed download that waits behind another when the app is killed
  scenario('resumes behind another, to be killed', 'startqueued', (_) async {
    await fresh();
    await engine.cancel('other');
    await engine.enqueue(await job('killed', rate: 2000000));
    await until('40%', () => fraction('killed') > .4);
    expect(await engine.pause('killed'), isTrue);
    await engine.enqueue(await job('other', rate: 1000000));
    await until('the other', () => fraction('other') > 0);
    expect(await engine.resume('killed', null), isTrue);
    await ask('/_reset');
    debugPrint('KILL ME');
    await Future<void>.delayed(const Duration(minutes: 1));
  });

  // The app's own repository: its states, cleanup and check
  scenario('the repository, to be killed', 'startrepo', (_) async {
    final (repo, store) = await openRepository();
    if (await store.get('repo') != null) await repo.delete('repo');
    await ask('/_reset');
    await repo.download(
      MediaItem(
        id: 'repo',
        title: const LocalizedText(en: 'Ranges Test'),
        kind: VideoKind.movies,
      ),
      source: (await _Media(ApiClient()).streams('repo')).single,
    );
    // the last range is slow, so the others end first
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (((await store.get('repo'))?.downloadedBytes ?? 0) < 26 << 20) {
      expect(DateTime.now().isBefore(end), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    debugPrint('KILL ME');
    await Future<void>.delayed(const Duration(minutes: 1));
  });

  scenario('the repository goes on and verifies', 'continuerepo', (_) async {
    final (repo, store) = await openRepository();
    final end = DateTime.now().add(const Duration(seconds: 60));
    late Download d;
    while (true) {
      d = (await store.get('repo'))!;
      if (d.status == DownloadStatus.complete) break;
      expect(d.status, isNot(DownloadStatus.failed), reason: d.problemDetail);
      expect(DateTime.now().isBefore(end), isTrue, reason: d.status.name);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(d.checked, DownloadCheck.verified);
    final asked = await ranges('repo');
    debugPrint('asked for ${asked.map((e) => e['range']).toList()}');
    // the ranges that had ended were never asked for again
    for (final start in [0, 8 << 20, 16 << 20]) {
      expect(asked.where((e) => e['start'] == start), hasLength(1));
    }
    await repo.delete('repo');
  });

  // iOS starts a killed app in the background when its transfers end
  scenario('only the engine', 'idle', (_) async {
    await Future<void>.delayed(const Duration(minutes: 1));
  });

  // What a kill in the middle of the join leaves: the second range appended
  // and its file gone, the third half appended
  scenario('leaves a join cut short', 'cutjoin', (_) async {
    await ask('/_reset');
    await engine.cancel('killed');
    await Future<void>.delayed(const Duration(seconds: 1));
    seen.clear();
    final task = engine.taskFor(await job('killed', rate: 100000000));
    await engine.enqueue(await job('killed', rate: 100000000));
    await untilState('killed', DownloaderState.complete);
    final file = File(await engine.pathOf(spot('killed')));
    final bytes = file.readAsBytesSync();
    file.deleteSync();
    const size = 8 << 20;
    File part(int i) => File('${file.parent.path}/.killed.mp4.$i.chunk.mp4');
    part(0).writeAsBytesSync(bytes.sublist(0, size * 5 ~/ 2));
    part(2).writeAsBytesSync(bytes.sublist(size * 2, size * 3));
    part(3).writeAsBytesSync(bytes.sublist(size * 3));
    final parent = task.toJson();
    final name = [
      for (final b in utf8.encode('killed'))
        b.toRadixString(16).padLeft(2, '0'),
    ].join();
    final support = await getApplicationSupportDirectory();
    File('${support.path}/background_downloader_ranges/$name.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'task': parent,
          'chunks': [
            for (var i = 0; i < 4; i++)
              {
                'parentTaskId': 'killed',
                'url': task.url,
                'filename': '.killed.mp4.$i.chunk.mp4',
                'fromByte': i * size,
                'toByte': (i + 1) * size - 1,
                'savedBytes': size,
                'status': 2,
                'progress': 1.0,
                'attempt': 1,
                'triesUsed': 0,
                'task': {
                  ...parent,
                  'taskId': 'killed-$i',
                  'taskType': 'DownloadTask',
                  'group': 'chunk',
                  'filename': '.killed.mp4.$i.chunk.mp4',
                },
              },
          ],
        }),
        flush: true,
      );
    await ask('/_reset');
    debugPrint('KILL ME');
    await Future<void>.delayed(const Duration(minutes: 1));
  });

  Future<void> continues(double most) async {
    final file = File(await engine.pathOf(spot('killed')));
    await until('the file', file.existsSync, seconds: 60);
    // the event, or what the engine recorded when iOS woke the app for the
    // end while nobody was looking (the repository reads both)
    KnownTask? known;
    final end = DateTime.now().add(const Duration(seconds: 15));
    while (known?.state != DownloaderState.complete) {
      expect(DateTime.now().isBefore(end), isTrue, reason: '${known?.state}');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      known = (await engine.known())['killed'];
    }
    await verify('killed');
    final bytes = (await ranges(
      'killed',
    )).fold<int>(0, (n, e) => n + (e['end'] as int) - (e['start'] as int) + 1);
    debugPrint('asked for ${bytes / (32 << 20)} of the file');
    expect(bytes, lessThan((32 << 20) * most));
  }

  scenario(
    'continues after the kill',
    'continue',
    (_) => continues(1.05), // the first run's requests are counted too
  );
  scenario('continues from what it had', 'continuequeued', (_) async {
    await continues(.7); // 40% was saved
  });

  scenario('speed on the live CDN', 'speed', (_) async {
    final seconds = const int.fromEnvironment(
      'IOS_RANGES_SECONDS',
      defaultValue: 12,
    );
    final api = ApiClient();
    final sources = await MediaRepository(api).streams('4328', fresh: true);
    final source = sources.firstWhere(
      (s) => (s.resolution ?? '').contains('1080'),
    );
    final probe = await api.probeStream(source.url);
    debugPrint('probe: $probe');
    for (final count in [1, 4, 6, 6, 4, 1]) {
      final id = 'speed-$count-${DateTime.now().millisecondsSinceEpoch}';
      await engine.enqueue(
        DownloadJob(
          taskId: id,
          url: source.url,
          headers: ApiClient.defaultHeaders,
          spot: spot(id),
          displayName: id,
          ranges: count,
        ),
      );
      // Progress comes in steps of 2% (15 MB of this file) or more, so the
      // time is from one report to another, not the clock's
      final reports = <(DateTime, DownloaderProgress)>[];
      final sub = engine.events.listen((e) {
        if (e is DownloaderProgress && e.taskId == id && e.fraction > 0) {
          reports.add((DateTime.now(), e));
        }
      });
      await until('$id runs', () => reports.isNotEmpty);
      await Future<void>.delayed(Duration(seconds: seconds));
      await sub.cancel();
      final ((from, first), (to, last)) = (reports.first, reports.last);
      final mb =
          (last.fraction - first.fraction) *
          last.expectedBytes! /
          to.difference(from).inMilliseconds /
          1000;
      debugPrint(
        'SPEED $count ranges: ${mb.toStringAsFixed(1)} MB/s '
        '(${reports.length} reports)',
      );
      await engine.cancel(id);
      await untilState(id, DownloaderState.canceled);
      final dir = await dirOf(id);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });
}
