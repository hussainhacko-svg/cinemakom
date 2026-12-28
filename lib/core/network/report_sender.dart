import 'dart:convert';
import 'dart:io';

/// Sends crash reports to our relay (docs/CRASHES.md §4), from Linux: Android
/// has Sentry's SDK for it. Not Cinemana's, so nothing of
/// `ApiClient.defaultHeaders` goes along.
class ReportSender {
  const ReportSender(this.address);

  /// `https://<key>@reports.cinemakom.com/1`: the key says which app it is,
  /// and every copy of the app has it.
  final String address;

  static const _limit = Duration(seconds: 15);

  /// Whether the relay is done with [report], sent or refused for good.
  /// `false`: no connection, or it's busy, so it's worth another try. Never
  /// throws.
  Future<bool> send(Map<String, Object?> report) async {
    final client = HttpClient()
      ..connectionTimeout = _limit
      ..userAgent = 'Cinemakom';
    try {
      final to = Uri.parse(address);
      final body = utf8.encode(jsonEncode(report));
      final request = await client
          .postUrl(
            Uri(
              scheme: to.scheme,
              host: to.host,
              port: to.hasPort ? to.port : null,
              path: '/api${to.path}/envelope/',
            ),
          )
          .timeout(_limit);
      request.headers
        ..set(
          'x-sentry-auth',
          'Sentry sentry_version=7, sentry_key=${to.userInfo}',
        )
        ..set('content-type', 'application/x-sentry-envelope')
        ..set('content-encoding', 'gzip');
      request.add(
        gzip.encode([
          ...utf8.encode('${jsonEncode({'event_id': report['event_id']})}\n'),
          ...utf8.encode(
            '${jsonEncode({'type': 'event', 'length': body.length})}\n',
          ),
          ...body,
          10,
        ]),
      );
      final answer = await request.close().timeout(_limit);
      await answer.drain<void>().timeout(_limit);
      return answer.statusCode < 500 && answer.statusCode != 429;
    } on Object {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
