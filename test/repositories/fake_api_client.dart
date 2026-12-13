import 'dart:io';

import 'package:cinemakom/core/network/api_client.dart';
import 'package:cinemakom/core/network/api_endpoints.dart';
import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/network/cdn.dart';
import 'package:dio/dio.dart';

import '../fixture.dart';

/// Answers requests from [routes]: the first route whose matcher accepts the
/// request wins. A route value can be JSON, an [ApiException] to throw, or a
/// function of the request. Unmatched requests throw.
class FakeApiClient implements ApiClient {
  FakeApiClient(this.routes);

  final List<(bool Function(ApiRequest), Object? Function(ApiRequest))> routes;

  @override
  Duration get retryDelay => Duration.zero;

  @override
  List<String> get nodes => cdnNodes;

  @override
  FakeApiClient get ungated => this;
  final requests = <ApiRequest>[];

  /// A route matching requests whose path starts with [prefix].
  static (bool Function(ApiRequest), Object? Function(ApiRequest)) path(
    String prefix,
    Object? response,
  ) => (
    (r) => r.path.startsWith(prefix),
    (r) => response is Object? Function(ApiRequest) ? response(r) : response,
  );

  /// Like [path], answering with a captured fixture.
  static (bool Function(ApiRequest), Object? Function(ApiRequest)) fixtureAt(
    String prefix,
    String name,
  ) => path(prefix, fixture(name));

  @override
  Future<Object?> fetch(ApiRequest request, {CancelToken? cancelToken}) async {
    requests.add(request);
    for (final (matches, respond) in routes) {
      if (!matches(request)) continue;
      final value = respond(request);
      if (value is ApiException) throw value;
      return value;
    }
    throw StateError('No fake route for $request');
  }

  @override
  Future<String> fetchText(String url) async =>
      '${await fetch(ApiRequest(url))}';

  /// Answered by a route for the path `size:<url>` (an `int`), else `null`.
  @override
  Future<int?> contentLength(String url) async {
    try {
      final value = await fetch(ApiRequest('size:$url'));
      return value is int ? value : null;
    } on Object {
      return null;
    }
  }

  /// Answered by a route for the path `probe:<url>` (a [StreamProbe], or a
  /// function of the `If-Match` it was given, the request's `ifMatch`
  /// query); without one, the probe failed, as offline. Records each call.
  @override
  Future<StreamProbe> probeStream(String url, {String? ifMatch}) async {
    probes.add((url, ifMatch));
    try {
      final value = await fetch(
        ApiRequest('probe:$url', query: {'ifMatch': ?ifMatch}),
      );
      return value is StreamProbe ? value : const ProbeFailed('not a probe');
    } on Object {
      return const ProbeFailed('no fake route');
    }
  }

  /// Every [probeStream] call: the URL and its `If-Match`.
  final probes = <(String, String?)>[];

  /// Writes what a route answers for [url] to [path].
  @override
  Future<void> downloadFile(String url, String path) async {
    final body = await fetch(ApiRequest(url));
    await File(path).writeAsString('$body');
  }
}

const offline = ApiException(ApiErrorKind.network, message: 'offline');
