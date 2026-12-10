/// The video CDN: `cdn.shabakaty.com` answers `302` to one of six nodes,
/// always the same one for a file, and every node serves the same bytes for
/// the same signed path and query (docs/API.md §3, *How the CDN serves
/// files*, *Node failures*). Only `lib/core/network` builds these URLs.
library;

/// The nodes in the order a download tries them when one answers `503`
/// (docs/DOWNLOADS.md §13.2 rule 14, §13.5): cndw1 and cndw3 served every
/// failing file in the deep dive; cndw2, the one that failed, is last.
const cdnNodes = [
  'cndw1.shabakaty.com',
  'cndw3.shabakaty.com',
  'cndw4.shabakaty.com',
  'cndw5.shabakaty.com',
  'cndw6.shabakaty.com',
  'cndw2.shabakaty.com',
];

/// The CDN's front: it answers `302` to the file's node, or `503`.
const cdnFront = 'cdn.shabakaty.com';

/// Whether [url] is a video on the CDN, at its front or on one of [nodes]:
/// a file [ApiClient.probeStream] can look for on the other nodes.
bool isOnCdn(String url, {List<String> nodes = cdnNodes}) {
  final origin = originOf(url);
  return [
    cdnFront,
    ...nodes,
  ].any((host) => originOf(onNode(url, host)) == origin);
}

/// [url] with its scheme, host and port replaced by [node]'s (a host, or a
/// `scheme://host:port` origin), keeping its path and query: the same file
/// from another node.
String onNode(String url, String node) {
  final uri = Uri.parse(url);
  final origin = node.contains('://')
      ? Uri.parse(node)
      : Uri(scheme: uri.scheme, host: node);
  return uri
      .replace(scheme: origin.scheme, host: origin.host, port: origin.port)
      .toString();
}

/// [fresh], a front URL the API just gave, on the node [current] was
/// served from, when it was one of [nodes]: a new run of a download
/// continues where its file was served, never back through a front whose
/// redirect leads to a node that answered `503` (§13 rule 14).
String onSameNode(
  String fresh,
  String current, {
  List<String> nodes = cdnNodes,
}) {
  final origin = originOf(current);
  final isNode = nodes.any((n) => originOf(onNode(current, n)) == origin);
  return isNode ? onNode(fresh, origin) : fresh;
}

/// The `scheme://host[:port]` of [url], as [onNode] takes it.
String originOf(String url) {
  final uri = Uri.parse(url);
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  ).toString();
}

/// What asking a node for a file's first byte found ([ApiClient.probeStream]).
sealed class StreamProbe {
  const StreamProbe();
}

/// A node serves the file: download it from [url] (the node's URL, not the
/// front's), [size] bytes with [etag] (`null` when not sent).
class ProbeServed extends StreamProbe {
  const ProbeServed({
    required this.url,
    required this.size,
    required this.etag,
    this.md5,
    this.tried = const [],
  });

  final String url;
  final int? size;

  /// The ETag as sent, quotes included: what `If-Match` takes back.
  final String? etag;

  /// `x-amz-meta-md5chksum` (base64), when sent.
  final String? md5;

  /// The places that answered `503` before this node, in order: the front
  /// (`cdn.shabakaty.com`) when it refused, then nodes. For the log.
  final List<String> tried;

  /// The node's `scheme://host[:port]`.
  String get node => originOf(url);
}

/// The file isn't the one `If-Match` named any more (`412`): it changed on
/// the server, so a download must start over.
class ProbeChanged extends StreamProbe {
  const ProbeChanged();
}

/// Every node answered `503`: the file is gone (docs/API.md §3, *Files no
/// node serves*), not the network.
class ProbeGone extends StreamProbe {
  const ProbeGone();
}

/// Another HTTP answer ([status]): `403` is a URL that has expired.
class ProbeRefused extends StreamProbe {
  const ProbeRefused(this.status);

  final int status;
}

/// No answer: the network, a timeout, or an answer that makes no sense.
class ProbeFailed extends StreamProbe {
  const ProbeFailed(this.reason);

  final String reason;
}
