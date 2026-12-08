// F0 spike (docs/DOWNLOADS.md §13.4), thrown away once F0 is written up:
// what the real background_downloader does when the server behaves like the
// CDN or fails like it. Needs tool/f0_server.py running:
//
//   tool/f0_server.py &
//   fvm flutter test integration_test/f0_spike_test.dart -d linux
//
// On a phone: `adb reverse tcp:8771 tcp:8771` and `tcp:8772 tcp:8772` first.
// Each test prints one `F0RESULT {...}` line with what was seen.
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:cinemakom/core/downloads/background_file_downloader.dart';
import 'package:cinemakom/core/network/api_client.dart';
import 'package:cinemakom/data/repositories/media_repository.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const server = String.fromEnvironment(
  'F0_SERVER',
  defaultValue: 'http://127.0.0.1:8771',
);
const only = String.fromEnvironment('F0_ONLY');
// kill1: start downloads and kill the process at 30%; kill2: what is left.
// kill: both in one install: the first launch is kill1 (it leaves a marker),
// a relaunch (`adb shell am start`, no reinstall) is kill2.
const phase = String.fromEnvironment('F0_PHASE');
// Bytes per second a connection for the parallel cases and their baseline.
const slowRate = 1000000;
// The big case's bytes per second a connection (empty: the server's own).
const bigRate = String.fromEnvironment('F0_BIG_RATE');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final fd = FileDownloader();
  final updates = <(Duration, TaskUpdate)>[];
  final clock = Stopwatch()..start();
  late Directory dir;
  late String partial;
  late Map<String, dynamic> meta;
  var killedBefore = false;
  final run = DateTime.now().millisecondsSinceEpoch;

  setUpAll(() async {
    final base = Platform.isAndroid
        ? (await getExternalStorageDirectory())!.path
        : Directory.systemTemp.path;
    dir = Directory(p.join(base, phase.isEmpty ? 'f0-$run' : 'f0-kill'))
      ..createSync(recursive: true);
    partial = p.join(dir.path, '.partial');
    killedBefore = File(p.join(dir.path, '.killed')).existsSync();
    Directory(partial).createSync();
    await fd.configure(
      androidConfig: [
        (Config.useCacheDir, Config.never),
        (Config.runInForeground, Config.always),
        (Config.tempFilePath, partial),
      ],
      desktopConfig: [(Config.tempFilePath, partial)],
    );
    fd.configureNotification(
      running: const TaskNotification('{displayName}', '{progress}'),
      progressBar: true,
    );
    fd.updates.listen((u) => updates.add((clock.elapsed, u)));
    await fd.start();
    if (Platform.isAndroid) {
      // Granted from the PC (adb shell pm grant … POST_NOTIFICATIONS), so the
      // notifications can be counted with dumpsys.
      for (var i = 0; i < 120; i++) {
        if (await fd.permissions.status(PermissionType.notifications) ==
            PermissionStatus.granted) {
          break;
        }
        if (i == 0) debugPrint('F0 waiting for the notification permission');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    meta = jsonDecode((await http.get(Uri.parse('$server/_meta'))).body);
    debugPrint('F0 meta $meta dir ${dir.path}');
  });

  Future<List<dynamic>> serverLog() async =>
      jsonDecode((await http.get(Uri.parse('$server/_log'))).body);

  Future<void> resetServer() => http.get(Uri.parse('$server/_reset'));

  DownloadTask task(
    String mode,
    String name, {
    int retries = 0,
    Map<String, String> extra = const {},
    String query = '',
  }) => DownloadTask(
    taskId: '$name-$run',
    url: '$server/$mode/$name-$run$query',
    headers: {'Range': 'bytes=0-', ...extra},
    baseDirectory: BaseDirectory.root,
    directory: dir.path,
    filename: '$name.mp4',
    displayName: name,
    updates: Updates.statusAndProgress,
    retries: retries,
    transferHints: {TransferHint.userInitiated, TransferHint.largeFile},
  );

  List<(Duration, TaskUpdate)> of(String taskId) =>
      updates.where((u) => u.$2.task.taskId == taskId).toList();

  TaskStatusUpdate? lastStatus(String taskId) =>
      of(taskId).map((u) => u.$2).whereType<TaskStatusUpdate>().lastOrNull;

  double lastProgress(String taskId) =>
      of(taskId)
          .map((u) => u.$2)
          .whereType<TaskProgressUpdate>()
          .where((u) => u.progress >= 0)
          .lastOrNull
          ?.progress ??
      0;

  Future<T> until<T>(String what, T? Function() f, {int seconds = 120}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (true) {
      if (f() case final v?) return v;
      if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<TaskStatusUpdate> finalOf(String id, {int seconds = 120}) => until(
    'a final status of $id',
    () => switch (lastStatus(id)) {
      final s? when s.status.isFinalState || s.status == TaskStatus.paused => s,
      _ => null,
    },
    seconds: seconds,
  );

  String timeline(String id) => of(id)
      .map(
        (u) => switch (u.$2) {
          TaskStatusUpdate(:final status, :final exception) =>
            '${u.$1.inMilliseconds}ms ${status.name}'
                '${exception == null ? '' : ' [${exception.runtimeType}: ${exception.description}]'}',
          TaskProgressUpdate(:final progress) =>
            '${u.$1.inMilliseconds}ms ${(progress * 100).toStringAsFixed(1)}%',
        },
      )
      .join(' | ');

  Map<String, Object?> fileState(String name) {
    final f = File(p.join(dir.path, '$name.mp4'));
    final temps = Directory(partial).listSync().whereType<File>().toList();
    return {
      'file': f.existsSync() ? f.lengthSync() : null,
      'md5ok': f.existsSync()
          ? md5.convert(f.readAsBytesSync()).toString() == meta['md5']
          : null,
      'tempFiles': [for (final t in temps) t.lengthSync()],
    };
  }

  Map<String, Object?> mapped(TaskStatusUpdate s) {
    final d = BackgroundFileDownloader.statusFrom(
      s.task.taskId,
      s.status,
      s.exception,
      responseStatusCode: s.responseStatusCode,
    );
    return {
      'app': d.state.name,
      'httpCode': d.httpCode,
      'connectionError': d.connectionError,
      'timedOut': d.timedOut,
      'fileError': d.fileError,
      'resumeError': d.resumeError,
    };
  }

  Future<void> report(String name, String id, Map<String, Object?> more) async {
    final log = await serverLog();
    final out = {
      'test': name,
      'platform': Platform.operatingSystem,
      'timeline': timeline(id),
      ...fileState(name),
      'node': [
        for (final e in log)
          if (e['port'] == 'node')
            {
              'method': e['method'],
              'range': e['range'],
              'ifMatch': e['ifMatch'],
              'answer': e['answer'],
              'event': e['event'],
              'sent': e['sent'],
              'quietFor': e['quietFor'],
            }..removeWhere((k, v) => v == null),
      ],
      ...more,
    };
    debugPrint('F0RESULT ${jsonEncode(out)}');
  }

  bool skip(String name) => only.isNotEmpty && !only.split(',').contains(name);

  test('1a a body cut short, no retries', () async {
    const name = 'cut0';
    if (skip(name)) return;
    await resetServer();
    final t = task('cutalways', name);
    expect(await fd.enqueue(t), isTrue);
    final s = await finalOf(t.taskId);
    await report(name, t.taskId, {
      ...mapped(s),
      'resumeData': (await fd.database.recordForId(t.taskId))?.status.name,
    });
  });

  test('1b a body cut once, one retry', () async {
    const name = 'cut1';
    if (skip(name)) return;
    await resetServer();
    final t = task('cutonce', name, retries: 1);
    expect(await fd.enqueue(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
    );
    await report(name, t.taskId, mapped(s));
  });

  test('1c a connection that goes silent, no retries', () async {
    const name = 'silent0';
    if (skip(name)) return;
    await resetServer();
    final t = task('silent', name);
    expect(await fd.enqueue(t), isTrue);
    final s = await finalOf(t.taskId, seconds: 900);
    // Give the server a moment to notice the client left.
    await Future<void>.delayed(const Duration(seconds: 3));
    await report(name, t.taskId, mapped(s));
  }, timeout: const Timeout(Duration(minutes: 16)));

  test('2a If-Match through the 302', () async {
    const name = 'ifmatch';
    if (skip(name)) return;
    await resetServer();
    final t = task('ok', name, extra: {'If-Match': meta['etag'] as String});
    expect(await fd.enqueue(t), isTrue);
    final s = await finalOf(t.taskId);
    await report(name, t.taskId, mapped(s));
  });

  test('2b If-Match kept on pause and resume', () async {
    const name = 'ifmatchresume';
    if (skip(name)) return;
    await resetServer();
    final t = task('ok', name, extra: {'If-Match': meta['etag'] as String});
    expect(await fd.enqueue(t), isTrue);
    await until('30%', () => lastProgress(t.taskId) >= 0.3 ? true : null);
    expect(await fd.pause(t), isTrue);
    await until(
      'paused',
      () => lastStatus(t.taskId)?.status == TaskStatus.paused ? true : null,
    );
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(await fd.resume(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
    );
    await report(name, t.taskId, mapped(s));
  });

  test('2c the file changes between pause and resume, with If-Match', () async {
    const name = 'changed';
    if (skip(name)) return;
    await resetServer();
    final t = task('changed', name, extra: {'If-Match': '"v1"'}, retries: 2);
    expect(await fd.enqueue(t), isTrue);
    await until('30%', () => lastProgress(t.taskId) >= 0.3 ? true : null);
    expect(await fd.pause(t), isTrue);
    await until(
      'paused',
      () => lastStatus(t.taskId)?.status == TaskStatus.paused ? true : null,
    );
    expect(await fd.resume(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 60,
    );
    await report(name, t.taskId, {
      ...mapped(s),
      'responseStatusCode': s.responseStatusCode,
      'canResumeAfter': await fd.taskCanResume(t),
    });
  });

  test('2d the file changes between pause and resume, without', () async {
    const name = 'changednoif';
    if (skip(name)) return;
    await resetServer();
    final t = task('changed', name, retries: 2);
    expect(await fd.enqueue(t), isTrue);
    await until('30%', () => lastProgress(t.taskId) >= 0.3 ? true : null);
    expect(await fd.pause(t), isTrue);
    await until(
      'paused',
      () => lastStatus(t.taskId)?.status == TaskStatus.paused ? true : null,
    );
    expect(await fd.resume(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 60,
    );
    await report(name, t.taskId, mapped(s));
  });

  test('2e a wrong If-Match from the start, two retries', () async {
    const name = 'wrongif';
    if (skip(name)) return;
    await resetServer();
    final t = task('ok', name, extra: {'If-Match': '"nope"'}, retries: 2);
    expect(await fd.enqueue(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 60,
    );
    await report(name, t.taskId, {
      ...mapped(s),
      'responseStatusCode': s.responseStatusCode,
    });
  });

  test('2f a 503 from the node, one retry', () async {
    const name = 'node503';
    if (skip(name)) return;
    await resetServer();
    final t = task('fail503', name, retries: 1);
    expect(await fd.enqueue(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 60,
    );
    await report(name, t.taskId, {
      ...mapped(s),
      'responseStatusCode': s.responseStatusCode,
    });
  });

  // --- 3: ParallelDownloadTask with the two spike patches -----------------

  Future<List<String>> chunkDirs() async => {
    partial,
    (await getTemporaryDirectory()).path,
    (await getApplicationDocumentsDirectory()).path,
    if (Platform.isAndroid) (await getApplicationSupportDirectory()).path,
  }.toList();

  /// Files the chunks may be in: name, folder, size.
  Future<List<String>> chunkFiles() async => [
    for (final d in await chunkDirs())
      if (Directory(d).existsSync())
        for (final f in Directory(d).listSync().whereType<File>())
          if (p.basename(f.path).startsWith('chunk_') ||
              p.basename(f.path).startsWith('com.bbflight') ||
              p.basename(f.path).startsWith('.chunk_'))
            '${p.basename(f.path)} in $d: ${f.lengthSync()}',
  ];

  /// The most GETs the node was serving at once (from its log).
  int maxConcurrent(List<dynamic> log) {
    // Each transfer lasts (end - start + 1) / rate seconds.
    const rate = slowRate;
    final spans = [
      for (final e in log)
        if (e['port'] == 'node' &&
            e['answer'] == 206 &&
            e['range'] != 'bytes=0-0')
          (
            (e['t'] as num).toDouble(),
            (e['t'] as num).toDouble() + (e['sending'] as num) / rate,
          ),
    ];
    var best = 0;
    for (final s in spans) {
      final n = spans.where((o) => o.$1 <= s.$1 && o.$2 > s.$1).length;
      if (n > best) best = n;
    }
    return best;
  }

  ParallelDownloadTask ptask(String name, {int retries = 0}) =>
      ParallelDownloadTask(
        taskId: '$name-$run',
        url: '$server/ok/$name-$run?rate=$slowRate',
        headers: {'Range': 'bytes=0-', 'If-Match': meta['etag'] as String},
        chunks: 4,
        baseDirectory: BaseDirectory.root,
        directory: dir.path,
        filename: '$name.mp4',
        displayName: name,
        updates: Updates.statusAndProgress,
        retries: retries,
        allowPause: true,
      );

  test('3a four chunks, pause and resume', () async {
    const name = 'par4';
    if (skip(name)) return;
    await resetServer();
    final t = ptask(name);
    final started = clock.elapsed;
    expect(await fd.enqueue(t), isTrue);
    await until('30%', () => lastProgress(t.taskId) >= 0.3 ? true : null);
    expect(await fd.pause(t), isTrue);
    final paused = await until(
      'paused',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status == TaskStatus.paused => s,
        final s? when s.status.isFinalState => s,
        _ => null,
      },
    );
    await Future<void>.delayed(const Duration(seconds: 2));
    final whilePaused = await chunkFiles();
    final resumeData = await fd.taskCanResume(t);
    final resumed = await fd.resume(t);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 180,
    );
    final log = await serverLog();
    await report(name, t.taskId, {
      ...mapped(s),
      'pausedAs': paused.status.name,
      'canResume': resumeData,
      'resumed': resumed,
      'chunkFilesWhilePaused': whilePaused,
      'chunkFilesAfter': await chunkFiles(),
      'chunkDirs': await chunkDirs(),
      'maxConcurrent': maxConcurrent(log),
      'seconds': (clock.elapsed - started).inMilliseconds / 1000,
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  /// Samples where the chunk files are every 100 ms until stopped: the most
  /// bytes seen in each folder, and when chunk files were first and last
  /// seen outside the partial folder (the finished chunks, before the join).
  ({Future<Map<String, Object?>> Function() stop}) sampleChunks({
    String? dest,
  }) {
    var running = true;
    final most = <String, int>{};
    Duration? firstOut, lastOut, destSeen;
    var mostTotal = 0;
    final done = () async {
      final dirs = await chunkDirs();
      while (running) {
        if (dest != null && destSeen == null && File(dest).existsSync()) {
          destSeen = clock.elapsed;
        }
        var total = 0;
        for (final d in dirs) {
          if (!Directory(d).existsSync()) continue;
          var bytes = 0;
          for (final f in Directory(d).listSync().whereType<File>()) {
            final n = p.basename(f.path);
            if (n.startsWith('chunk_') || n.startsWith('com.bbflight')) {
              try {
                bytes += f.lengthSync();
              } on Object {
                // Gone meanwhile.
              }
            }
          }
          total += bytes;
          if (bytes > (most[d] ?? 0)) most[d] = bytes;
          if (bytes > 0 && d != partial) {
            firstOut ??= clock.elapsed;
            lastOut = clock.elapsed;
          }
        }
        if (dest != null && File(dest).existsSync()) {
          try {
            total += File(dest).lengthSync();
          } on Object {
            // Gone meanwhile.
          }
        }
        if (total > mostTotal) mostTotal = total;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }();
    return (
      stop: () async {
        running = false;
        await done;
        return {
          'mostBytesByFolder': most,
          'finishedChunksSeenFor': firstOut == null
              ? null
              : (lastOut! - firstOut!).inMilliseconds / 1000,
          'finishedChunksFirstSeenAt': firstOut?.inMilliseconds,
          'destinationFirstSeenAt': destSeen?.inMilliseconds,
          'mostBytesAtOnce': mostTotal,
        };
      },
    );
  }

  test('3b four chunks, no pause (speed)', () async {
    const name = 'par4speed';
    if (skip(name)) return;
    await resetServer();
    final t = ptask(name);
    final started = clock.elapsed;
    final sampler = sampleChunks();
    expect(await fd.enqueue(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 180,
    );
    final log = await serverLog();
    await report(name, t.taskId, {
      ...mapped(s),
      'maxConcurrent': maxConcurrent(log),
      'seconds': (clock.elapsed - started).inMilliseconds / 1000,
      'completeAt': of(t.taskId).last.$1.inMilliseconds,
      ...await sampler.stop(),
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('3c one connection (speed baseline)', () async {
    const name = 'single';
    if (skip(name)) return;
    await resetServer();
    final t = task('ok', name, query: '?rate=$slowRate');
    final started = clock.elapsed;
    expect(await fd.enqueue(t), isTrue);
    final s = await finalOf(t.taskId, seconds: 180);
    await report(name, t.taskId, {
      ...mapped(s),
      'seconds': (clock.elapsed - started).inMilliseconds / 1000,
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('3d four chunks under the app\'s holding queue (2)', () async {
    const name = 'parqueue';
    if (skip(name)) return;
    await resetServer();
    await fd.configure(globalConfig: [(Config.holdingQueue, (2, null, null))]);
    final t = ptask(name);
    final started = clock.elapsed;
    expect(await fd.enqueue(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 300,
    );
    final log = await serverLog();
    await fd.configure(
      globalConfig: [(Config.holdingQueue, (null, null, null))],
    );
    await report(name, t.taskId, {
      ...mapped(s),
      'maxConcurrent': maxConcurrent(log),
      'seconds': (clock.elapsed - started).inMilliseconds / 1000,
    });
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('3e two parallel downloads under the holding queue (2)', () async {
    const name = 'pardeadlock';
    if (skip(name)) return;
    await resetServer();
    await fd.configure(globalConfig: [(Config.holdingQueue, (2, null, null))]);
    final a = ptask('${name}a');
    final b = ptask('${name}b');
    expect(await fd.enqueue(a), isTrue);
    expect(await fd.enqueue(b), isTrue);
    await Future<void>.delayed(const Duration(seconds: 45));
    final out = {
      'a': lastProgress(a.taskId),
      'b': lastProgress(b.taskId),
      'aStatus': lastStatus(a.taskId)?.status.name,
      'bStatus': lastStatus(b.taskId)?.status.name,
      'chunkGets': [
        for (final e in await serverLog())
          if (e['port'] == 'node' && e['range'] != 'bytes=0-0') e['range'],
      ],
    };
    await fd.cancelTasksWithIds([a.taskId, b.taskId]);
    await fd.configure(
      globalConfig: [(Config.holdingQueue, (null, null, null))],
    );
    await report(name, a.taskId, out);
  }, timeout: const Timeout(Duration(minutes: 3)));

  // --- 4: the process killed mid-download (desktop; F0_PHASE) -------------

  test('4 kill1: killed at 30%', () async {
    if (phase != 'kill1' && !(phase == 'kill' && !killedBefore)) return;
    File(p.join(dir.path, '.killed')).writeAsStringSync('$run');
    await resetServer();
    final par = ptask('killpar');
    final one = task('ok', 'killone');
    expect(await fd.enqueue(par), isTrue);
    expect(await fd.enqueue(one), isTrue);
    await until(
      '30%',
      () => lastProgress(par.taskId) >= 0.3 && lastProgress(one.taskId) >= 0.1
          ? true
          : null,
    );
    debugPrint(
      'F0RESULT ${jsonEncode({'test': 'kill1', 'par': lastProgress(par.taskId), 'one': lastProgress(one.taskId), 'files': await chunkFiles()})}',
    );
    Process.killPid(pid, ProcessSignal.sigkill);
  });

  test('4 kill2: what is left after the kill', () async {
    if (phase != 'kill2' && !(phase == 'kill' && killedBefore)) return;
    File(p.join(dir.path, '.killed')).deleteSync();
    await Future<void>.delayed(const Duration(seconds: 8));
    final records = await fd.database.allRecords();
    final live = await fd.allTasks(allGroups: true);
    final out = <String, Object?>{
      'test': 'kill2',
      'records': [
        for (final r in records)
          '${r.taskId} ${r.task.runtimeType} ${r.status.name} '
              '${(r.progress * 100).toStringAsFixed(1)}%',
      ],
      'live': [for (final t in live) '${t.taskId} ${t.group}'],
      'filesBefore': await chunkFiles(),
    };
    for (final r in records) {
      if (r.taskId.startsWith('kill')) {
        out['resume ${r.taskId}'] = await fd.resume(r.task as DownloadTask);
      }
    }
    await Future<void>.delayed(const Duration(seconds: 10));
    out['after'] = {
      for (final r in records)
        if (r.taskId.startsWith('kill'))
          r.taskId:
              '${lastStatus(r.taskId)?.status.name} '
              '${(lastProgress(r.taskId) * 100).toStringAsFixed(1)}%',
    };
    out['filesAfter'] = await chunkFiles();
    debugPrint('F0RESULT ${jsonEncode(out)}');
  });

  // --- 4b: the join of a big file (F0_ONLY=big; server started with --file)

  test('4b a big file in four ranges: the join', () async {
    if (skip('big')) return;
    await resetServer();
    final dest = p.join(dir.path, 'big.mp4');
    final t = ParallelDownloadTask(
      taskId: 'big-$run',
      url: '$server/ok/big-$run${bigRate.isEmpty ? '' : '?rate=$bigRate'}',
      headers: {'Range': 'bytes=0-', 'If-Match': meta['etag'] as String},
      chunks: 4,
      baseDirectory: BaseDirectory.root,
      directory: dir.path,
      filename: 'big.mp4',
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 3,
    );
    final started = clock.elapsed;
    final sampler = sampleChunks(dest: dest);
    expect(await fd.enqueue(t), isTrue);
    final s = await until(
      'done',
      () => switch (lastStatus(t.taskId)) {
        final s? when s.status.isFinalState => s,
        _ => null,
      },
      seconds: 3000,
    );
    final completeAt = of(t.taskId).last.$1;
    final samples = await sampler.stop();
    final f = File(dest);
    final hashed = Stopwatch()..start();
    final got = f.existsSync()
        ? (await md5.bind(f.openRead()).first).toString()
        : null;
    final seen = samples['destinationFirstSeenAt'] as int?;
    debugPrint(
      'F0RESULT ${jsonEncode({'test': 'big', 'platform': Platform.operatingSystem, 'status': s.status.name, 'exception': s.exception?.description, 'size': f.existsSync() ? f.lengthSync() : null, 'sizeOk': f.existsSync() && f.lengthSync() == meta['size'], 'md5Ok': got == meta['md5'], 'hashSeconds': hashed.elapsedMilliseconds / 1000, 'seconds': (completeAt - started).inMilliseconds / 1000, 'joinSeconds': seen == null ? null : (completeAt.inMilliseconds - seen) / 1000, ...samples})}',
    );
    if (f.existsSync()) f.deleteSync();
  }, timeout: const Timeout(Duration(minutes: 55)));

  // --- 5: the live CDN (F0_ONLY=live), Friends S1E1 1080p, 709 MB ----------

  test('5 live: four ranges, then one connection', () async {
    if (skip('live')) return;
    final source = (await MediaRepository(
      ApiClient(),
    ).streams('4328', fresh: true)).firstWhere((s) => s.label == '1080p');
    final probe = http.Request('GET', Uri.parse(source.url))
      ..headers.addAll({...ApiClient.defaultHeaders, 'Range': 'bytes=0-0'});
    final head = await http.Client().send(probe);
    await head.stream.drain<void>();
    final etag = head.headers['etag']!;
    final size = int.parse(head.headers['content-range']!.split('/').last);
    final b64 = head.headers['x-amz-meta-md5chksum'];
    final wantMd5 = b64 == null
        ? null
        : base64Decode(b64)
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join();
    final headers = {
      ...ApiClient.defaultHeaders,
      'Range': 'bytes=0-',
      'If-Match': etag,
    };
    Future<Map<String, Object?>> one(Task t, String name) async {
      final started = clock.elapsed;
      final sampler = sampleChunks();
      expect(await fd.enqueue(t), isTrue);
      final s = await until(
        'done',
        () => switch (lastStatus(t.taskId)) {
          final s? when s.status.isFinalState => s,
          _ => null,
        },
        seconds: 900,
      );
      final seconds = (clock.elapsed - started).inMilliseconds / 1000;
      final samples = await sampler.stop();
      final f = File(p.join(dir.path, '$name.mp4'));
      final hashed = Stopwatch()..start();
      final got = f.existsSync()
          ? (await md5.bind(f.openRead()).first).toString()
          : null;
      final out = {
        'status': s.status.name,
        'exception': s.exception?.description,
        'seconds': seconds,
        'MBps': (size / 1e6 / seconds).toStringAsFixed(1),
        'size': f.existsSync() ? f.lengthSync() : null,
        'sizeOk': f.existsSync() && f.lengthSync() == size,
        'md5': got,
        'md5Ok': wantMd5 != null && got == wantMd5,
        'hashSeconds': hashed.elapsedMilliseconds / 1000,
        'completeAt': of(t.taskId).last.$1.inMilliseconds,
        ...samples,
      };
      if (f.existsSync()) f.deleteSync();
      return out;
    }

    final par = await one(
      ParallelDownloadTask(
        taskId: 'live4-$run',
        url: source.url,
        headers: headers,
        chunks: 4,
        baseDirectory: BaseDirectory.root,
        directory: dir.path,
        filename: 'live4.mp4',
        updates: Updates.statusAndProgress,
        allowPause: true,
      ),
      'live4',
    );
    final single = await one(
      DownloadTask(
        taskId: 'live1-$run',
        url: source.url,
        headers: headers,
        baseDirectory: BaseDirectory.root,
        directory: dir.path,
        filename: 'live1.mp4',
        updates: Updates.statusAndProgress,
        transferHints: {TransferHint.userInitiated, TransferHint.largeFile},
      ),
      'live1',
    );
    debugPrint(
      'F0RESULT ${jsonEncode({'test': 'live', 'platform': Platform.operatingSystem, 'size': size, 'etag': etag, 'md5chksum': wantMd5, 'four': par, 'one': single})}',
    );
  }, timeout: const Timeout(Duration(minutes: 30)));

  tearDownAll(() {
    if (phase == 'kill1' || phase == 'kill') return;
    try {
      dir.deleteSync(recursive: true);
    } on Object {
      // Leave it.
    }
  });
}
