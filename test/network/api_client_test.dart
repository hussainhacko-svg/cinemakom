import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cinemakom/core/diagnostics/event_log.dart';
import 'package:cinemakom/core/network/api_client.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/network/cdn.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_reachability.dart';

/// Answers every request with [respond] and remembers what was sent.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);

  final ResponseBody Function(RequestOptions options, String? body) respond;
  final requests = <(RequestOptions, String?)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = requestStream == null
        ? null
        : utf8.decode(await requestStream.expand((b) => b).toList());
    requests.add((options, body));
    return respond(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

(ApiClient, _FakeAdapter) _client(
  ResponseBody Function(RequestOptions, String?) respond,
) {
  final adapter = _FakeAdapter(respond);
  final dio = ApiClient.createDio()..httpClientAdapter = adapter;
  return (ApiClient(dio: dio, retryDelay: Duration.zero), adapter);
}

void main() {
  test('sends the shared headers to the base URL', () async {
    final (client, adapter) = _client((_, _) => _json('[]'));
    await client.fetch(ApiEndpoints.banners());
    final options = adapter.requests.single.$1;
    expect(options.uri.toString(), '${ApiClient.baseUrl}banner/level/0');
    for (final e in ApiClient.defaultHeaders.entries) {
      expect(options.headers[e.key], e.value);
    }
  });

  test('decodes JSON even when the content type is wrong', () async {
    final (client, _) = _client((_, _) => _json('[{"nb":"1"}]'));
    expect(await client.fetch(ApiEndpoints.banners()), [
      {'nb': '1'},
    ]);
  });

  test('large bodies are decoded off the main isolate', () async {
    final big = jsonEncode([
      for (var i = 0; i < 3000; i++) {'nb': '$i', 'en_title': 'Title $i'},
    ]);
    expect(big.length, greaterThan(ApiClient.isolateThreshold));
    final (client, _) = _client((_, _) => _json(big));
    expect(await client.fetch(ApiEndpoints.banners()), hasLength(3000));
  });

  test('empty body is null', () async {
    final (client, _) = _client((_, _) => _json('  '));
    expect(await client.fetch(ApiEndpoints.banners()), isNull);
  });

  test('query parameters are sent', () async {
    final (client, adapter) = _client((_, _) => _json('{}'));
    await client.fetch(
      ApiEndpoints.videosByCategory(categoryId: '84', kind: VideoKind.series),
    );
    final q = adapter.requests.single.$1.uri.queryParameters;
    expect(q, {
      'categoryID': '84',
      'orderby': 'desc',
      'videoKind': '2',
      'offset': '0',
      'level': '0',
    });
  });

  test('POST getVideosByIds sends a form body', () async {
    final (client, adapter) = _client((_, _) => _json('[]'));
    await client.fetch(ApiEndpoints.videosByIds(['1', '2']));
    final (options, body) = adapter.requests.single;
    expect(options.method, 'POST');
    expect(options.contentType, startsWith(Headers.formUrlEncodedContentType));
    expect(Uri.splitQueryString(body!), {'ids': '[1, 2]'});
  });

  test('JSON POST to an absolute URL bypasses the base URL', () async {
    final (client, adapter) = _client(
      (_, _) => _json('{"recommendations": []}'),
    );
    await client.fetch(ApiEndpoints.recommendations('7', title: 'X'));
    final (options, body) = adapter.requests.single;
    expect(options.uri.toString(), ApiEndpoints.recommendationUrl);
    expect(options.contentType, startsWith(Headers.jsonContentType));
    expect(jsonDecode(body!), {
      'MovieId': '7',
      'MovieName': 'X',
      'ReProcessIfExpired': true,
    });
  });

  test('HTTP 400 with {msg} becomes an http ApiException', () async {
    final (client, _) = _client(
      (_, _) => _json('{"msg":"bad id"}', status: 400),
    );
    await expectLater(
      client.fetch(ApiEndpoints.videoInfo('x')),
      throwsA(
        isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.http)
            .having((e) => e.statusCode, 'status', 400)
            .having((e) => e.message, 'message', 'bad id'),
      ),
    );
  });

  test('invalid JSON becomes invalidResponse', () async {
    final (client, _) = _client((_, _) => _json('<html>oops</html>'));
    await expectLater(
      client.fetch(ApiEndpoints.banners()),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.invalidResponse,
        ),
      ),
    );
  });

  test('connection failures become network errors', () async {
    final (client, _) = _client(
      (options, _) => throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      ),
    );
    await expectLater(
      client.fetch(ApiEndpoints.banners()),
      throwsA(
        isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.network),
      ),
    );
  });

  group('retries', () {
    test('a GET failing with a network error or 5xx is retried once', () async {
      var calls = 0;
      final (client, _) = _client((options, _) {
        calls++;
        if (calls == 1) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'reset',
          );
        }
        return _json('[]');
      });
      expect(await client.fetch(ApiEndpoints.banners()), isEmpty);
      expect(calls, 2);

      var calls503 = 0;
      final (c503, _) = _client((_, _) {
        calls503++;
        return _json('', status: 503);
      });
      await expectLater(
        c503.fetch(ApiEndpoints.banners()),
        throwsA(isA<ApiException>()),
      );
      expect(calls503, 2);
    });

    test('4xx answers and POSTs are not retried', () async {
      var calls = 0;
      final (client, _) = _client((_, _) {
        calls++;
        return _json('[]', status: 400);
      });
      await expectLater(
        client.fetch(ApiEndpoints.videoInfo('1')),
        throwsA(isA<ApiException>()),
      );
      expect(calls, 1);

      var posts = 0;
      final (poster, _) = _client((_, _) {
        posts++;
        return _json('', status: 503);
      });
      await expectLater(
        poster.fetch(ApiEndpoints.videosByIds(['1'])),
        throwsA(isA<ApiException>()),
      );
      expect(posts, 1);
    });
  });

  test('at most maxConcurrent requests run at once', () async {
    var running = 0, peak = 0;
    final adapter = _FakeAdapter((_, _) => _json('[]'));
    final dio = ApiClient.createDio()
      ..httpClientAdapter = _DelayedAdapter(adapter, () {
        running++;
        if (running > peak) peak = running;
      }, () => running--);
    final client = ApiClient(dio: dio, maxConcurrent: 3);
    await Future.wait([
      for (var i = 0; i < 10; i++) client.fetch(ApiEndpoints.banners()),
    ]);
    expect(peak, 3);
    expect(adapter.requests, hasLength(10));
  });

  // The flight recorder (lib/core/diagnostics): failures, retries and
  // slow answers, never a query, a signed link's token or a search.
  group('in the log', () {
    List<String> net() => [
      for (final e in EventLog.instance.recent)
        if (e.tag == 'net') e.message,
    ];

    test('a retry, then the failure, with the path and how long', () async {
      final (client, _) = _client((_, _) => _json('', status: 503));
      await expectLater(
        client.fetch(ApiEndpoints.banners()),
        throwsA(isA<ApiException>()),
      );
      expect(net(), hasLength(2));
      expect(net().first, 'GET banner/level/0: http 503, trying again');
      expect(
        net().last,
        matches(r'^GET banner/level/0 failed after \d+ ms: http 503'),
      );
    });

    test('a success is no line', () async {
      final (client, _) = _client((_, _) => _json('[]'));
      await client.fetch(ApiEndpoints.banners());
      expect(net(), isEmpty);
    });

    test('a search is never written down', () async {
      final (client, _) = _client((_, _) => _json('', status: 500));
      await expectLater(
        client.fetch(ApiEndpoints.titleSearch('my secret search')),
        throwsA(isA<ApiException>()),
      );
      final segments = ApiEndpoints.titleSearch('my secret search').path
          .split('/');
      final encoded = segments[segments.indexOf('video_title_search') + 1];
      expect(net(), isNotEmpty);
      for (final line in net()) {
        expect(line, contains('video_title_search/…'));
        expect(line, isNot(contains('secret')));
        expect(line, isNot(contains(encoded)));
      }
    });

    test('a signed link: its host and path, never its token', () async {
      const url =
          'https://cnth2.shabakaty.com/sub/a.srt?Expires=1795089600&Signature=SECRET';
      final (client, _) = _client(
        (options, _) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'failed for $url',
        ),
      );
      await expectLater(client.fetchText(url), throwsA(isA<ApiException>()));
      expect(net(), isNotEmpty);
      for (final line in net()) {
        expect(line, contains('cnth2.shabakaty.com/sub/a.srt'));
        expect(line, isNot(contains('SECRET')));
        expect(line, isNot(contains('Expires=')));
      }
    });

    test('logPlace and scrubForLog', () {
      expect(ApiClient.logPlace('videoInfo/id/5'), 'videoInfo/id/5');
      expect(
        ApiClient.logPlace('https://cdn.x/v/1.mp4?Signature=s&Expires=1'),
        'cdn.x/v/1.mp4',
      );
      expect(
        ApiClient.scrubForLog('GET https://a/b?token=x, then (https://c?d=e)'),
        'GET https://a/b?…, then (https://c?…)',
      );
    });
  });

  group('contentLength', () {
    /// A body that never ends, counting what was read of it and whether
    /// the connection was let go.
    (Stream<Uint8List>, int Function(), bool Function()) endless() {
      var sent = 0;
      var closed = false;
      late final StreamController<Uint8List> c;
      c = StreamController<Uint8List>(
        onListen: () async {
          while (!closed) {
            sent += 1 << 20;
            c.add(Uint8List(1 << 20));
            await Future<void>.delayed(Duration.zero);
          }
        },
        onCancel: () => closed = true,
      );
      return (c.stream, () => sent, () => closed);
    }

    test('the size from Content-Range, and the range asked for', () async {
      final (client, adapter) = _client(
        (_, _) => ResponseBody.fromString(
          'x',
          206,
          headers: {
            'content-range': ['bytes 0-0/3000000000'],
            'content-length': ['1'],
          },
        ),
      );
      expect(await client.contentLength('https://cdn/v.mp4'), 3000000000);
      expect(adapter.requests.single.$1.headers['Range'], 'bytes=0-0');
    });

    // A server that ignores Range sends the whole video. The old code read
    // it into memory: for a 4 GB film, 4 GB, for every quality at once.
    test('a server that ignores the range: the size, never the body', () async {
      final (body, sent, closed) = endless();
      final (client, _) = _client(
        (_, _) => ResponseBody(
          body,
          200,
          headers: {
            'content-length': ['4000000000'],
          },
        ),
      );
      final size = await client
          .contentLength('https://cdn/v.mp4')
          .timeout(const Duration(seconds: 5));
      expect(size, 4000000000);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(closed(), isTrue, reason: 'the connection is let go');
      expect(sent(), lessThanOrEqualTo(4 << 20), reason: 'read ${sent()} B');
    });

    test('an error answer is let go too, and gives no size', () async {
      final (body, sent, closed) = endless();
      final (client, _) = _client((_, _) => ResponseBody(body, 403));
      final size = await client
          .contentLength('https://cdn/v.mp4')
          .timeout(const Duration(seconds: 5));
      expect(size, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(closed(), isTrue);
      expect(sent(), lessThanOrEqualTo(4 << 20));
    });
  });
  group('probeStream', () {
    const path = '/vascin14/m.mp4?Expires=1&Signature=s';
    const front = 'https://cdn.shabakaty.com$path';

    ResponseBody answer(int status, [Map<String, List<String>>? headers]) =>
        ResponseBody.fromString('', status, headers: headers ?? {});

    ResponseBody served() => answer(206, {
      'content-range': ['bytes 0-0/155710174'],
      'ETag': ['"4be3e5c6b8a3f0d1c2e9a7b6d5c4f3e2"'],
      'x-amz-meta-md5chksum': ['S+PlxrijPNHC6ae21cTz4g=='],
    });

    /// A CDN whose front sends the file to [node], with each node's answer
    /// from [nodes] (503 when missing), and the front's own answer [front].
    (ApiClient, _FakeAdapter) cdn({
      String? node = 'cndw2.shabakaty.com',
      int front = 302,
      Map<String, ResponseBody Function()> nodes = const {},
    }) => _client((o, _) {
      final host = o.uri.host;
      if (host == 'cdn.shabakaty.com') {
        return front == 302
            ? answer(302, {
                'location': ['https://$node$path'],
              })
            : answer(front);
      }
      return (nodes[host] ?? () => answer(503))();
    });

    List<String> hosts(_FakeAdapter a) => [
      for (final (o, _) in a.requests) o.uri.host,
    ];

    test('the front\'s node serves it: its URL, size, ETag and MD5', () async {
      final (client, adapter) = cdn(
        node: 'cndw5.shabakaty.com',
        nodes: {'cndw5.shabakaty.com': served},
      );
      final probe = await client.probeStream(front) as ProbeServed;
      expect(probe.url, 'https://cndw5.shabakaty.com$path');
      expect(probe.size, 155710174);
      expect(probe.etag, '"4be3e5c6b8a3f0d1c2e9a7b6d5c4f3e2"');
      expect(probe.md5, 'S+PlxrijPNHC6ae21cTz4g==');
      expect(probe.tried, isEmpty);
      expect(hosts(adapter), ['cdn.shabakaty.com', 'cndw5.shabakaty.com']);
      for (final (o, _) in adapter.requests) {
        expect(o.headers['Range'], 'bytes=0-0');
        expect(o.followRedirects, isFalse);
        expect(o.headers.containsKey('If-Match'), isFalse);
      }
    });

    test('its node answers 503: the next in order, skipping it', () async {
      final (client, adapter) = cdn(
        nodes: {
          'cndw1.shabakaty.com': () => answer(503),
          'cndw3.shabakaty.com': served,
        },
      );
      final probe = await client.probeStream(front) as ProbeServed;
      expect(probe.url, 'https://cndw3.shabakaty.com$path');
      expect(probe.tried, [
        'https://cndw2.shabakaty.com',
        'https://cndw1.shabakaty.com',
      ]);
      expect(hosts(adapter), [
        'cdn.shabakaty.com',
        'cndw2.shabakaty.com',
        'cndw1.shabakaty.com',
        'cndw3.shabakaty.com',
      ]);
    });

    test('the front answers 503: the nodes in order', () async {
      final (client, adapter) = cdn(
        front: 503,
        nodes: {'cndw1.shabakaty.com': served},
      );
      final probe = await client.probeStream(front) as ProbeServed;
      expect(probe.url, 'https://cndw1.shabakaty.com$path');
      expect(hosts(adapter), ['cdn.shabakaty.com', 'cndw1.shabakaty.com']);
      // The log says so: the front's refusal counts as a place tried.
      expect(probe.tried, ['https://cdn.shabakaty.com']);
      expect(
        EventLog.instance.recent.last.message,
        endsWith('503 at cdn.shabakaty.com, served by cndw1.shabakaty.com'),
      );
    });

    test('503 from every node: gone, after each node once', () async {
      final (client, adapter) = cdn();
      expect(await client.probeStream(front), isA<ProbeGone>());
      final asked = hosts(adapter).skip(1).toList();
      expect(asked.toSet(), cdnNodes.toSet());
      expect(asked, hasLength(cdnNodes.length));
      expect(asked.first, 'cndw2.shabakaty.com', reason: 'its node first');
    });

    test('If-Match goes to every request; a 412 is a changed file', () async {
      final (client, adapter) = cdn(
        nodes: {'cndw2.shabakaty.com': () => answer(412)},
      );
      expect(
        await client.probeStream(front, ifMatch: '"abc"'),
        isA<ProbeChanged>(),
      );
      for (final (o, _) in adapter.requests) {
        expect(o.headers['If-Match'], '"abc"');
      }
    });

    test('a 403 is refused, without trying other nodes', () async {
      final (client, adapter) = cdn(
        nodes: {'cndw2.shabakaty.com': () => answer(403)},
      );
      expect(
        await client.probeStream(front),
        isA<ProbeRefused>().having((p) => p.status, 'status', 403),
      );
      expect(hosts(adapter), hasLength(2));
    });

    test('a node URL starts at that node', () async {
      final (client, adapter) = cdn(nodes: {'cndw3.shabakaty.com': served});
      final probe = await client.probeStream(
        'https://cndw6.shabakaty.com$path',
      ) as ProbeServed;
      expect(probe.url, 'https://cndw3.shabakaty.com$path');
      expect(hosts(adapter).take(3), [
        'cndw6.shabakaty.com',
        'cndw1.shabakaty.com',
        'cndw3.shabakaty.com',
      ]);
    });

    test('no answer: failed, never thrown', () async {
      final (client, _) = _client(
        (o, _) => throw DioException.connectionError(
          requestOptions: o,
          reason: 'offline',
        ),
      );
      expect(await client.probeStream(front), isA<ProbeFailed>());
    });

    test('a full answer (200) gives the size from Content-Length', () async {
      final (client, _) = cdn(
        nodes: {
          'cndw2.shabakaty.com': () => answer(200, {
            'content-length': ['42'],
          }),
        },
      );
      expect((await client.probeStream(front) as ProbeServed).size, 42);
    });

    test('nothing of the query reaches the log', () async {
      final (client, _) = cdn(nodes: {'cndw1.shabakaty.com': served});
      await client.probeStream(front);
      final log = EventLog.instance.recent.map((e) => e.message).join('\n');
      expect(log, contains('503 at cndw2.shabakaty.com'));
      expect(log, contains('served by cndw1.shabakaty.com'));
      expect(log, isNot(contains('Signature')));
    });
  });

  group('cdn URLs', () {
    test('a fresh URL keeps the node a download was served from', () {
      const fresh = 'https://cdn.shabakaty.com/b/m.mp4?Expires=2&Signature=n';
      expect(
        onSameNode(fresh, 'https://cndw3.shabakaty.com/b/m.mp4?Expires=1'),
        'https://cndw3.shabakaty.com/b/m.mp4?Expires=2&Signature=n',
      );
      expect(
        onSameNode(fresh, 'https://cdn.shabakaty.com/b/m.mp4?Expires=1'),
        fresh,
        reason: 'still the front: its redirect decides',
      );
      expect(
        onSameNode(fresh, 'https://elsewhere.example/m.mp4'),
        fresh,
        reason: 'not a node',
      );
    });

    test('a video on the CDN: its front or a node, nowhere else', () {
      expect(isOnCdn('https://cdn.shabakaty.com/b/m.mp4?Expires=1'), isTrue);
      expect(isOnCdn('https://cndw2.shabakaty.com/b/m.mp4'), isTrue);
      expect(isOnCdn('http://127.0.0.1:8765/clip.mp4'), isFalse);
      expect(isOnCdn('https://cnth2.shabakaty.com/sub.vtt'), isFalse);
      expect(
        isOnCdn(
          'http://127.0.0.1:8772/a.mp4',
          nodes: const ['http://127.0.0.1:8772'],
        ),
        isTrue,
        reason: 'a stand-in node, as the download tests use',
      );
    });

    test('the same path and query on another node', () {
      expect(
        onNode(
          'https://cdn.shabakaty.com/a/b.mp4?x=1&y=2',
          'cndw3.shabakaty.com',
        ),
        'https://cndw3.shabakaty.com/a/b.mp4?x=1&y=2',
      );
      expect(
        onNode(
          'https://cndw2.shabakaty.com/a.mp4?x=1',
          'http://127.0.0.1:8772',
        ),
        'http://127.0.0.1:8772/a.mp4?x=1',
      );
      expect(
        originOf('http://127.0.0.1:8772/a.mp4?x=1'),
        'http://127.0.0.1:8772',
      );
      expect(
        originOf('https://cndw1.shabakaty.com/a.mp4'),
        'https://cndw1.shabakaty.com',
      );
    });
  });

  group('while Cinemana cannot be reached (docs/OFFLINE.md §4.2)', () {
    /// A client whose requests hang until cancelled, as on mobile data.
    (ApiClient, _SilentAdapter, FakeReachability) silent({
      bool answers = true,
    }) {
      final adapter = _SilentAdapter();
      final reach = FakeReachability(answers: answers)..start();
      addTearDown(reach.dispose);
      return (
        ApiClient(
          dio: ApiClient.createDio()..httpClientAdapter = adapter,
          retryDelay: Duration.zero,
          reach: reach,
        ),
        adapter,
        reach,
      );
    }

    Matcher fails(ApiErrorKind kind) =>
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', kind));

    test('a request waiting for an answer is cut, not timed out', () async {
      final (client, adapter, reach) = silent();
      final request = expectLater(
        client.fetch(ApiEndpoints.banners()),
        fails(ApiErrorKind.offline),
      );
      await pumpEventQueue();
      expect(adapter.sent, 1);
      reach.lose(network: false);
      await request;
      expect(adapter.sent, 1, reason: 'not retried');
    });

    test('the next ones are not even sent, and not logged', () async {
      final (client, adapter, reach) = silent();
      await pumpEventQueue();
      reach.lose(network: false);
      await pumpEventQueue();
      await expectLater(
        client.fetch(ApiEndpoints.banners()),
        fails(ApiErrorKind.offline),
      );
      expect(adapter.sent, 0);
      expect(
        EventLog.instance.recent.where((e) => e.message.contains('banner')),
        isEmpty,
      );
    });

    test("the downloads' client goes on as before", () async {
      final (client, adapter, reach) = silent();
      await pumpEventQueue();
      reach.lose(network: false);
      await pumpEventQueue();
      unawaited(
        client.ungated
            .fetch(ApiEndpoints.banners())
            .then((_) {}, onError: (_) {}),
      );
      await pumpEventQueue();
      expect(adapter.sent, 1);
    });

    test('an answer, even an error, says it can be reached', () async {
      final reach = _Told();
      addTearDown(reach.dispose);
      final client = ApiClient(
        dio: ApiClient.createDio()
          ..httpClientAdapter = _FakeAdapter(
            (_, _) => _json('{}', status: 404),
          ),
        retryDelay: Duration.zero,
        reach: reach,
      );
      await expectLater(
        client.fetch(ApiEndpoints.banners()),
        fails(ApiErrorKind.http),
      );
      expect((reach.heard, reach.suspected), (1, 0));
    });

    test('another host answering says nothing about Cinemana', () async {
      final reach = _Told();
      addTearDown(reach.dispose);
      final client = ApiClient(
        dio: ApiClient.createDio()
          ..httpClientAdapter = _FakeAdapter((_, _) => _json('[]')),
        reach: reach,
      );
      await client.fetch(ApiEndpoints.recommendations('1'));
      expect((reach.heard, reach.suspected), (0, 0));
    });

    test('a server never connected to is asked once', () async {
      final (client, adapter) = _client(
        (o, _) => throw DioException.connectionTimeout(
          timeout: ApiClient.connectTimeout,
          requestOptions: o,
        ),
      );
      await expectLater(
        client.fetch(ApiEndpoints.banners()),
        fails(ApiErrorKind.timeout),
      );
      expect(adapter.requests, hasLength(1));
    });

    test('a real server that takes the connection and says nothing', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final sockets = <Socket>[];
      server.listen(sockets.add);
      addTearDown(() async {
        for (final s in sockets) {
          s.destroy();
        }
        await server.close();
      });
      final reach = FakeReachability()..start();
      addTearDown(reach.dispose);
      final client = ApiClient(
        dio: ApiClient.createDio()
          ..options.baseUrl = 'http://127.0.0.1:${server.port}/',
        reach: reach,
      );
      final watch = Stopwatch()..start();
      final request = expectLater(
        client.fetch(ApiEndpoints.banners()),
        fails(ApiErrorKind.offline),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(sockets, hasLength(1));
      reach.lose(network: false);
      await request;
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });
}

/// Holds each request for a moment so overlapping requests can be counted.
class _DelayedAdapter implements HttpClientAdapter {
  _DelayedAdapter(this.inner, this.onStart, this.onEnd);

  final _FakeAdapter inner;
  final void Function() onStart;
  final void Function() onEnd;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onStart();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    onEnd();
    return inner.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

class _Told extends FakeReachability {
  var heard = 0;
  var suspected = 0;

  @override
  void answered() => heard++;

  @override
  void suspect() => suspected++;
}

/// Never answers.
class _SilentAdapter implements HttpClientAdapter {
  var sent = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    sent++;
    return Completer<ResponseBody>().future;
  }

  @override
  void close({bool force = false}) {}
}
