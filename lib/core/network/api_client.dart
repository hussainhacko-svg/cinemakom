import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:dio/dio.dart';

import '../diagnostics/crash_reports.dart';
import '../diagnostics/event_log.dart';
import 'api_endpoints.dart';
import 'api_exception.dart';
import 'cdn.dart';
import 'reachability.dart';

/// The single HTTP client for the Cinemana API.
///
/// Pure Dart (no Flutter imports) so `tool/capture_fixtures.dart` can use it.
class ApiClient {
  ApiClient({
    Dio? dio,
    void Function(String message)? log,
    int maxConcurrent = 6,
    this.retryDelay = const Duration(milliseconds: 500),
    this.nodes = cdnNodes,
    this._reach,
  }) : _dio = dio ?? createDio(log: log),
       _slots = _Slots(maxConcurrent);

  ApiClient._ungated(ApiClient gated)
    : _dio = gated._dio,
      _slots = gated._slots,
      retryDelay = gated.retryDelay,
      nodes = gated.nodes,
      _reach = null;

  static const String baseUrl = 'https://cinemana.shabakaty.com/api/android/';

  static const Duration timeout = Duration(seconds: 30);

  /// Connecting takes about 20 ms on Earthlink. On any other network it
  /// never happens (docs/OFFLINE.md §1.1).
  static const Duration connectTimeout = Duration(seconds: 10);

  /// Sent with **every** request to Cinemana: API calls, images, video streams
  /// and downloads. Reuse this map, never copy it. As of 2026-11-19 the
  /// servers don't require them, but the website sends them, so we do too.
  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        'Chrome/120.0.0.0 Mobile Safari/537.36',
    'Referer': 'https://cinemana.shabakaty.com/',
    'Origin': 'https://cinemana.shabakaty.com',
  };

  static Dio createDio({void Function(String message)? log}) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: connectTimeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
        headers: defaultHeaders,
        // Decode JSON ourselves: the server's content types are unreliable.
        responseType: ResponseType.plain,
      ),
    );
    if (log != null) dio.interceptors.add(_LogInterceptor(log));
    return dio;
  }

  final Dio _dio;

  /// Knows whether Cinemana can be reached. While it can't, [fetch] fails at
  /// once instead of after a minute; it hears from here what answered and
  /// what didn't (docs/OFFLINE.md §4.2).
  final Reachability? _reach;

  /// This client without that gate: for the downloads, which have their own
  /// rules for a lost network (docs/OFFLINE.md O7), and the status page,
  /// which isn't Cinemana's.
  late final ApiClient ungated = _reach == null
      ? this
      : ApiClient._ungated(this);

  /// The server slows down badly under many parallel requests (20 at once
  /// took ~20 s), so at most this many run at a time; the rest wait.
  final _Slots _slots;

  /// Wait before the single retry of a failed GET.
  final Duration retryDelay;

  /// The CDN's nodes, in the order [probeStream] tries them ([cdnNodes];
  /// tests pass local servers).
  final List<String> nodes;

  /// Sends [request] and returns the decoded JSON (a `List`, `Map`, scalar or
  /// `null` for an empty body). Throws [ApiException] on any failure.
  ///
  /// A GET that fails with a network error, a timeout or a 5xx is retried
  /// once. 4xx answers, POSTs and servers that couldn't be connected to in
  /// [connectTimeout] are never retried.
  Future<Object?> fetch(ApiRequest request, {CancelToken? cancelToken}) =>
      _logged(
        '${request.method.name.toUpperCase()} ${logPlace(request.path)}',
        (retried) async {
          await _gate(request);
          await _slots.acquire();
          try {
            try {
              return await _send(request, cancelToken);
            } on ApiException catch (e) {
              if (!_isRetryable(request, e) ||
                  cancelToken?.isCancelled == true) {
                rethrow;
              }
              retried(e);
              await Future<void>.delayed(retryDelay);
              return await _send(request, cancelToken);
            }
          } finally {
            _slots.release();
          }
        },
      );

  /// A request this slow is logged even when it works.
  static const slowRequest = Duration(seconds: 5);

  /// Runs [run], logging (lib/core/diagnostics) a retry, a final failure
  /// or a slow answer of [what]. Successes aren't logged: they'd drown
  /// what matters.
  static Future<T> _logged<T>(
    String what,
    Future<T> Function(void Function(ApiException) retried) run,
  ) async {
    final watch = Stopwatch()..start();
    try {
      final result = await run(
        (e) => logEvent('net', '$what: ${_describe(e)}, trying again'),
      );
      if (watch.elapsed > slowRequest) {
        logEvent('net', '$what slow: ${watch.elapsedMilliseconds} ms');
      }
      return result;
    } on ApiException catch (e) {
      // One that wasn't sent isn't news: `Reachability` said why
      if (e.kind != ApiErrorKind.cancelled &&
          e.kind != ApiErrorKind.offline &&
          e.kind != ApiErrorKind.unreachable) {
        logEvent(
          'net',
          '$what failed after ${watch.elapsedMilliseconds} ms: '
              '${_describe(e)}',
        );
        if (e.statusCode case final status?) {
          CrashReports.note(ReportNote.http, number: status);
        }
      }
      rethrow;
    }
  }

  static String _describe(ApiException e) => [
    e.kind.name,
    ?e.statusCode?.toString(),
    if (e.message case final m? when m.isNotEmpty) scrubForLog(m),
  ].join(' ');

  /// Where a request went, for the log: the API path, or a CDN link's
  /// host and path. Never a query (signed-link tokens) or what was
  /// searched for (title search carries it in the path).
  static String logPlace(String pathOrUrl) {
    final uri = Uri.tryParse(pathOrUrl);
    final place = uri == null
        ? pathOrUrl.split('?').first
        : uri.hasScheme
        ? '${uri.host}${uri.path}'
        : uri.path;
    return place.replaceAll(
      RegExp(r'video_title_search/[^/]+'),
      'video_title_search/…',
    );
  }

  /// [text] without anything that looks like a query string.
  static String scrubForLog(String text) =>
      text.replaceAll(RegExp(r'\?[^\s,)]*'), '?…');

  /// Downloads a text file (a subtitle) from an absolute [url] with the
  /// shared headers, retried once like [fetch]. A UTF-8 BOM is dropped.
  Future<String> fetchText(String url) =>
      _logged('GET ${logPlace(url)}', (retried) => _fetchText(url, retried));

  Future<String> _fetchText(
    String url,
    void Function(ApiException) retried,
  ) async {
    Future<String> once() async {
      try {
        final response = await _dio.get<String>(url);
        final body = response.data ?? '';
        return body.startsWith('\uFEFF') ? body.substring(1) : body;
      } on DioException catch (e) {
        throw _mapDioError(e, url);
      }
    }

    await _slots.acquire();
    try {
      try {
        return await once();
      } on ApiException catch (e) {
        if (!_isRetryable(ApiRequest(url), e)) rethrow;
        retried(e);
        await Future<void>.delayed(retryDelay);
        return await once();
      }
    } finally {
      _slots.release();
    }
  }

  /// The size in bytes of the file at an absolute [url] (a stream), or
  /// `null` when the server doesn't say. The CDN answers HEAD with 403 (the
  /// URLs are signed for GET), so this asks for the first byte and reads
  /// the total from `Content-Range` (docs/API.md §3, File sizes).
  ///
  /// Only the headers are read, then the connection is closed: a server
  /// that ignores the range sends the whole video, which would otherwise be
  /// held in memory (or still downloaded). `Content-Length` is then the size.
  Future<int?> contentLength(String url) async {
    await _slots.acquire();
    final headersOnly = CancelToken();
    try {
      final response = await _dio.get<ResponseBody>(
        url,
        cancelToken: headersOnly,
        options: Options(
          headers: {'Range': 'bytes=0-0'},
          responseType: ResponseType.stream,
        ),
      );
      final range = response.headers.value('content-range');
      final total = range == null ? null : int.tryParse(range.split('/').last);
      return total ??
          int.tryParse(response.headers.value('content-length') ?? '');
    } on DioException {
      return null;
    } finally {
      // Dio reads the body itself; only cancelling closes the connection.
      headersOnly.cancel();
      _slots.release();
    }
  }

  /// Asks for the first byte of the stream at [url] and finds a node that
  /// serves it (docs/DOWNLOADS.md §13.2 rules 13 and 14): the front's `302`
  /// names the file's node; when it or the front answers `503`, the same
  /// path and query is tried on the other [nodes] in order. With [ifMatch]
  /// (an ETag), a file that changed answers `412`: [ProbeChanged].
  ///
  /// Only headers are read, as in [contentLength]. Never throws.
  Future<StreamProbe> probeStream(String url, {String? ifMatch}) async {
    final place = logPlace(url);
    final origin = originOf(url);
    final isNode = nodes.any((n) => originOf(onNode(url, n)) == origin);
    final order = <String>[];
    final tried = <String>[];
    if (isNode) {
      order.add(url);
    } else {
      switch (await _firstByte(url, ifMatch)) {
        case (final int status, final Headers headers)
            when status == 301 ||
                status == 302 ||
                status == 303 ||
                status == 307 ||
                status == 308:
          final location = headers.value('location');
          if (location == null) return const ProbeFailed('redirect, no place');
          order.add(Uri.parse(url).resolve(location).toString());
        case (503, _):
          // The front is down for this file: any node serves it.
          tried.add(origin);
        case (final int status, final Headers headers):
          return _probeAnswer(url, status, headers, const [], place);
        case final String reason:
          return ProbeFailed(reason);
      }
    }
    for (final n in nodes) {
      final candidate = onNode(url, n);
      if (!order.any((o) => originOf(o) == originOf(candidate))) {
        order.add(candidate);
      }
    }
    for (final candidate in order) {
      switch (await _firstByte(candidate, ifMatch)) {
        case (503, _):
          tried.add(originOf(candidate));
        case (final int status, final Headers headers):
          return _probeAnswer(candidate, status, headers, tried, place);
        case final String reason:
          return ProbeFailed(reason);
      }
    }
    logEvent('net', 'probe $place: 503 from every node (${order.length})');
    return const ProbeGone();
  }

  static StreamProbe _probeAnswer(
    String url,
    int status,
    Headers headers,
    List<String> tried,
    String place,
  ) {
    if (status == 412) return const ProbeChanged();
    if (status != 200 && status != 206) {
      logEvent('net', 'probe $place: HTTP $status at ${Uri.parse(url).host}');
      return ProbeRefused(status);
    }
    final range = headers.value('content-range');
    final total = range == null
        ? int.tryParse(headers.value('content-length') ?? '')
        : int.tryParse(range.split('/').last);
    if (tried.isNotEmpty) {
      logEvent(
        'net',
        'probe $place: 503 at ${[for (final t in tried) Uri.parse(t).host].join(", ")}'
            ', served by ${Uri.parse(url).host}',
      );
    }
    return ProbeServed(
      url: url,
      size: total,
      etag: headers.value('etag'),
      md5: headers.value('x-amz-meta-md5chksum'),
      tried: List.unmodifiable(tried),
    );
  }

  /// One `GET` of byte 0 of [url], redirects not followed: its status and
  /// headers, or why there was no answer. The body is never read.
  Future<Object> _firstByte(String url, String? ifMatch) async {
    await _slots.acquire();
    final headersOnly = CancelToken();
    try {
      final response = await _dio.get<ResponseBody>(
        url,
        cancelToken: headersOnly,
        options: Options(
          headers: {'Range': 'bytes=0-0', 'If-Match': ?ifMatch},
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
      return (response.statusCode ?? 0, response.headers);
    } on DioException catch (e) {
      return '${e.type.name}${e.error == null ? "" : ": ${e.error.runtimeType}"}';
    } finally {
      headersOnly.cancel();
      _slots.release();
    }
  }

  /// Saves the file at an absolute [url] (a subtitle) to [path] with the
  /// shared headers, retried once like [fetch]. Throws [ApiException].
  Future<void> downloadFile(String url, String path) => _logged(
    'GET ${logPlace(url)} to a file',
    (retried) => _downloadFile(url, path, retried),
  );

  Future<void> _downloadFile(
    String url,
    String path,
    void Function(ApiException) retried,
  ) async {
    Future<void> once() async {
      try {
        await _dio.download(url, path);
      } on DioException catch (e) {
        throw _mapDioError(e, url);
      }
    }

    await _slots.acquire();
    try {
      try {
        await once();
      } on ApiException catch (e) {
        if (!_isRetryable(ApiRequest(url), e)) rethrow;
        retried(e);
        await Future<void>.delayed(retryDelay);
        await once();
      }
    } finally {
      _slots.release();
    }
  }

  static bool _isRetryable(ApiRequest request, ApiException e) =>
      request.method == HttpMethod.get &&
      (e.kind == ApiErrorKind.network ||
          (e.kind == ApiErrorKind.timeout && !e.connecting) ||
          (e.kind == ApiErrorKind.http && (e.statusCode ?? 0) >= 500));

  /// Waits for the check going on while Cinemana can't be reached (Try again
  /// starts one), then throws if it still can't.
  Future<void> _gate(ApiRequest request) async {
    final reach = _reach;
    if (reach == null) return;
    if (reach.value.isAway) await reach.checking;
    if (reach.value.isAway) throw _awayError(reach, request);
  }

  static ApiException _awayError(Reachability reach, ApiRequest request) =>
      ApiException(
        reach.value.state == ReachState.noNetwork
            ? ApiErrorKind.offline
            : ApiErrorKind.unreachable,
        path: request.path,
      );

  Future<Object?> _send(ApiRequest request, CancelToken? cancelToken) async {
    final reach = _reach;
    if (reach == null) return _exchange(request, cancelToken);
    // It may have gone while this waited its turn
    if (reach.value.isAway) throw _awayError(reach, request);
    // recommend.shabakaty.com answering says nothing about the API
    final toApi = !request.path.startsWith('http');
    final token = CancelToken();
    if (cancelToken != null) {
      unawaited(cancelToken.whenCancel.then((_) => token.cancel()));
    }
    var cut = false;
    // Cut short when Cinemana turns out unreachable, unless it's answering
    final stop = reach.onAway(() {
      cut = true;
      token.cancel();
    });
    var told = false;
    void heard() {
      if (told) return;
      told = true;
      stop();
      if (toApi) reach.answered();
    }

    try {
      final result = await _exchange(request, token, onHeard: heard);
      heard();
      return result;
    } on ApiException catch (e) {
      if (cut) throw _awayError(reach, request);
      if (e.kind == ApiErrorKind.http ||
          e.kind == ApiErrorKind.invalidResponse) {
        heard();
      } else if (e.isConnection) {
        reach.suspect();
      }
      rethrow;
    } finally {
      stop();
    }
  }

  Future<Object?> _exchange(
    ApiRequest request,
    CancelToken? cancelToken, {
    void Function()? onHeard,
  }) async {
    final onBytes = onHeard == null ? null : (int _, int _) => onHeard();
    try {
      final Response<String> response = switch (request.method) {
        HttpMethod.get => await _dio.get<String>(
          request.path,
          queryParameters: request.query,
          cancelToken: cancelToken,
          onReceiveProgress: onBytes,
        ),
        HttpMethod.post => await _dio.post<String>(
          request.path,
          queryParameters: request.query,
          data: request.json != null ? jsonEncode(request.json) : request.form,
          options: Options(
            contentType: request.json != null
                ? Headers.jsonContentType
                : Headers.formUrlEncodedContentType,
          ),
          cancelToken: cancelToken,
          onReceiveProgress: onBytes,
        ),
      };
      return await decodeBodyAsync(response.data, path: request.path);
    } on DioException catch (e) {
      throw _mapDioError(e, request.path);
    }
  }

  /// Bodies above this size are decoded on a background isolate.
  static const int isolateThreshold = 50 * 1024;

  /// [decodeBody], on a background isolate for large bodies.
  static Future<Object?> decodeBodyAsync(String? body, {String? path}) async {
    if (body == null || body.length < isolateThreshold) {
      return decodeBody(body, path: path);
    }
    return Isolate.run(() => decodeBody(body, path: path));
  }

  /// Decodes a raw body. Empty bodies become `null`.
  static Object? decodeBody(String? body, {String? path}) {
    final text = body?.trim() ?? '';
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException catch (e) {
      throw ApiException(
        ApiErrorKind.invalidResponse,
        message: e.message,
        path: path,
      );
    }
  }

  static ApiException _mapDioError(DioException e, String path) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        return ApiException(ApiErrorKind.timeout, path: path, connecting: true);
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return ApiException(ApiErrorKind.timeout, path: path);
      case DioExceptionType.cancel:
        return ApiException(ApiErrorKind.cancelled, path: path);
      case DioExceptionType.badResponse:
        return ApiException(
          ApiErrorKind.http,
          statusCode: e.response?.statusCode,
          message: _serverMessage(e.response?.data),
          path: path,
        );
      case DioExceptionType.badCertificate:
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return ApiException(
          ApiErrorKind.network,
          message: e.message ?? e.error?.toString(),
          path: path,
        );
    }
  }

  /// Errors are usually HTTP 400 with `{msg}`.
  static String? _serverMessage(Object? data) {
    if (data is! String || data.isEmpty) return null;
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map && decoded['msg'] != null) {
        return decoded['msg'].toString();
      }
    } on FormatException {
      // Not JSON. Fall through to the raw text.
    }
    return data.length > 200 ? data.substring(0, 200) : data;
  }
}

class _LogInterceptor extends Interceptor {
  _LogInterceptor(this._log);

  final void Function(String) _log;
  final _started = <RequestOptions, Stopwatch>{};

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _started[options] = Stopwatch()..start();
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _log(
      '[api] ${response.statusCode} ${response.requestOptions.method} '
      '${response.requestOptions.uri} (${_ms(response.requestOptions)} ms)',
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _log(
      '[api] ERROR ${err.type.name} ${err.response?.statusCode ?? ''} '
      '${err.requestOptions.method} ${err.requestOptions.uri} '
      '(${_ms(err.requestOptions)} ms)',
    );
    handler.next(err);
  }

  int _ms(RequestOptions o) => _started.remove(o)?.elapsedMilliseconds ?? -1;
}

/// A counting semaphore.
class _Slots {
  _Slots(this._free) : assert(_free > 0);

  int _free;
  final _waiting = Queue<Completer<void>>();

  Future<void> acquire() {
    if (_free > 0) {
      _free--;
      return Future.value();
    }
    final waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  void release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _free++;
    }
  }
}
