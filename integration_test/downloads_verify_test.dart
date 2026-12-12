// Every finished download is checked (docs/DOWNLOADS.md §13.2 rule 12, F2):
// the real DownloadsRepository, background_downloader and the checker's
// isolate, on Linux.
//
// The live CDN, one file of each ETag kind (docs/API.md §3, the smallest of
// each kind in the survey's damage proof):
//  1. single part (ETag = MD5): 16675 240p, 14.6 MB;
//  2. 32 MiB parts with x-amz-meta-md5chksum: 18970 240p, 209.8 MB;
//  3. 32 MiB parts without it: 15689 720p, 1,078 MB;
//  4. 1 GiB parts: 3161219 720p, 1,074 MB.
// Each must finish "verified", the way its kind is checked, and the test
// checks the whole-file MD5 again by its own read where one applies.
// The local stand-in (tool/cdn_stand_in.py):
//  5. a copy with one bit changed on the way: "Damaged", the file deleted,
//     nothing downloaded again; Download again fetches it whole: verified.
//
//   tool/cdn_stand_in.py &
//   d=$(mktemp -d); XDG_DATA_HOME=$d/data XDG_CACHE_HOME=$d/cache \
//     XDG_STATE_HOME=$d/state TMPDIR=$d/tmp \
//     fvm flutter test integration_test/downloads_verify_test.dart -d linux
//
// About 2.4 GB from the CDN, 10–20 minutes on one connection.
import 'dart:convert';
import 'dart:io';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/downloads/background_file_downloader.dart';
import 'package:cinemakom/core/downloads/downloader.dart';
import 'package:cinemakom/core/downloads/file_check.dart';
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
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const standIn = 'http://127.0.0.1:8790';
const standInId = 'standin-verify';

/// The live API for real titles; the stand-in's front for its own.
class _Media extends MediaRepository {
  _Media(super.api);

  @override
  Future<List<VideoSource>> streams(String id, {bool fresh = false}) async =>
      id == standInId
      ? [VideoSource(url: '$standIn/v/$id.mp4?k=1', resolution: '240p')]
      : super.streams(id, fresh: fresh);

  @override
  Future<List<SubtitleTrack>> subtitles(String id) async =>
      id == standInId ? const [] : super.subtitles(id);
}

/// The live CDN's nodes for its URLs, the stand-in's for its own.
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
  late DownloadsRepository repo;
  final store = MemoryDownloadStore();
  // --dart-define=CINEMAKOM_DOWNLOAD_RANGES=4 runs it in ranges (F4).
  final engine = BackgroundFileDownloader(chunks: downloadRanges);

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('cinemakom-verify');
    final meta = await _get('$standIn/_meta') as Map<String, Object?>;
    final api = _Api(
      ApiClient(nodes: [for (final n in meta['nodes'] as List) '$n']),
    );
    repo = DownloadsRepository(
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
  });
  tearDownAll(() {
    repo.dispose();
    dir.deleteSync(recursive: true);
  });

  /// Waits until [videoId] is complete or failed.
  Future<(Download, Duration)> settled(
    String videoId, {
    Duration limit = const Duration(minutes: 20),
  }) async {
    final watch = Stopwatch()..start();
    while (true) {
      final d = await store.get(videoId);
      if (d != null &&
          (d.status == DownloadStatus.complete ||
              d.status == DownloadStatus.failed)) {
        return (d, watch.elapsed);
      }
      if (watch.elapsed > limit) fail('$videoId still ${d?.status} at $limit');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<File> fileOf(Download d) async => File(
    await engine.pathOf(FileSpot(d.baseDirectory, d.directory, d.fileName)),
  );

  /// Whether [videoId] was ever checked. From the log, not the row: with the
  /// parts hashed while downloading (Android, docs/DOWNLOADS.md §13.25) the
  /// check takes a few ms, too short to see in a row asked for now and then.
  bool wasChecked(String videoId) => EventLog.instance.recent.any(
    (e) =>
        e.message.startsWith('$videoId ') && e.message.contains('-> checking'),
  );

  String lastLog(String videoId) => EventLog.instance.recent
      .map((e) => e.message)
      .lastWhere((m) => m.startsWith('$videoId checking ->'), orElse: () => '');

  MediaItem item(String id) => MediaItem(
    id: id,
    title: LocalizedText(en: 'Verify $id'),
    kind: VideoKind.movies,
  );

  for (final (n, id, quality, kind, how) in [
    (1, '16675', '240p', 'single part', 'md5'),
    (2, '18970', '240p', '32 MiB parts, md5chksum', 'md5chksum'),
    (3, '15689', '720p', '32 MiB parts', 'parts 32 MiB x'),
    (4, '3161219', '720p', '1 GiB parts', 'parts 1 GiB x'),
  ]) {
    test('$n. $kind ($id $quality): verified', () async {
      final source = (await MediaRepository(
        ApiClient(),
      ).streams(id, fresh: true)).firstWhere((s) => s.label == quality);
      await repo.download(item(id), source: source);
      final (d, took) = await settled(id);
      expect(d.status, DownloadStatus.complete, reason: '${d.problemDetail}');
      expect(d.checked, DownloadCheck.verified);
      expect(wasChecked(id), isTrue, reason: 'it went through Checking');
      final line = lastLog(id);
      // With parts hashed while downloading, the multipart ETag is checked
      // rather than md5chksum (both hold)
      expect(
        line,
        how == 'md5chksum'
            ? anyOf(
                contains('verified (md5chksum'),
                contains('verified (parts 32 MiB x'),
              )
            : contains('verified ($how'),
      );
      final file = await fileOf(d);
      expect(file.lengthSync(), d.totalBytes);
      // The whole file read back from the disk, with none of the MD5s made
      // while downloading: what was written is what was hashed
      final onDisk = await checkFileNow(
        file.path,
        size: d.totalBytes,
        etag: d.etag,
        md5b64: d.md5Checksum,
      );
      expect(onDisk.outcome, FileCheckOutcome.verified, reason: onDisk.how);
      expect(onDisk.how, contains(how));
      // Our own read, for the kinds a whole-file MD5 settles.
      if (how == 'md5' || how == 'md5chksum') {
        final sum = (await md5.bind(file.openRead()).first).toString();
        final want = how == 'md5'
            ? d.etag!.replaceAll('"', '')
            : base64
                  .decode(d.md5Checksum!)
                  .map((b) => b.toRadixString(16).padLeft(2, '0'))
                  .join();
        expect(sum, want);
      }
      debugPrint(
        '[verify] $n $id $quality ${d.totalBytes} bytes ETag ${d.etag} '
        'md5chksum ${d.md5Checksum != null}: ${took.inSeconds} s in all; '
        '$line',
      );
      file.deleteSync();
    }, timeout: const Timeout(Duration(minutes: 25)));
  }

  test('5. a copy damaged on the way: "Damaged", deleted, never fetched '
      'again by itself; Download again gets it whole', () async {
    await _get('$standIn/_reset');
    final meta = await _get('$standIn/_meta') as Map<String, Object?>;
    await _get('$standIn/_corrupt');
    await repo.download(
      item(standInId),
      source: VideoSource(
        url: '$standIn/v/$standInId.mp4?k=1',
        resolution: '240p',
      ),
    );
    final (bad, _) = await settled(standInId);
    expect(wasChecked(standInId), isTrue);
    expect(bad.status, DownloadStatus.failed);
    expect(bad.problem, DownloadProblem.damaged);
    expect((await fileOf(bad)).existsSync(), isFalse, reason: 'deleted');
    debugPrint('[verify] 5 damaged: ${lastLog(standInId)}');

    // Nothing comes back by itself (decision 11).
    final served = (await _get('$standIn/_log') as List).length;
    await Future<void>.delayed(const Duration(seconds: 8));
    expect((await _get('$standIn/_log') as List).length, served);
    expect((await store.get(standInId))!.problem, DownloadProblem.damaged);

    expect(await repo.resume(standInId), isA<ResumeStarted>());
    final (good, _) = await settled(standInId);
    expect(good.status, DownloadStatus.complete, reason: good.problemDetail);
    expect(good.checked, DownloadCheck.verified);
    final file = await fileOf(good);
    expect((await md5.bind(file.openRead()).first).toString(), meta['md5']);
    final gets = [
      for (final e in await _get('$standIn/_log') as List)
        if ((e as Map)['method'] == 'GET' &&
            '${e['at']}'.startsWith('node') &&
            e['range'] != 'bytes=0-0')
          e['range'],
    ];
    // Whole, twice: on one connection the file from its start, in ranges
    // every range from its start (never a resume of the damaged bytes)
    final part = (meta['size']! as int) ~/ downloadRanges;
    final once = downloadRanges > 1
        ? [
            for (var i = 0; i < downloadRanges; i++)
              // the stand-in's 32 MiB split evenly
              'bytes=${i * part}-${(i + 1) * part - 1}',
          ]
        : ['bytes=0-'];
    expect(gets, hasLength(once.length * 2), reason: 'whole, twice: $gets');
    expect(gets.take(once.length).toSet(), once.toSet());
    expect(gets.skip(once.length).toSet(), once.toSet());
    debugPrint('[verify] 5 again: ${lastLog(standInId)}');
  });
}
