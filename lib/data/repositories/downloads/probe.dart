part of '../downloads_repository.dart';

/// The URL to download from: the node [probe] found serving the file
/// (§13 rule 14), else [fallback], the front's URL, whose redirect the
/// engine follows.
String _urlFrom(StreamProbe? probe, String fallback) =>
    probe is ProbeServed ? probe.url : fallback;

String? _etagFrom(StreamProbe? probe) =>
    probe is ProbeServed ? probe.etag : null;

String? _md5From(StreamProbe? probe) => probe is ProbeServed ? probe.md5 : null;

int? _sizeFrom(StreamProbe? probe) =>
    probe is ProbeServed && (probe.size ?? 0) > 0 ? probe.size : null;

/// What [probe] says can't be downloaded at all: a file no node serves
/// (every node answered 503, docs/API.md §3) or one the CDN says isn't
/// there. Anything else (the network, a refused link) is left to the
/// engine and its retries, from the front's URL.
DownloadProblem? _probeProblem(StreamProbe? probe) => switch (probe) {
  ProbeGone() => DownloadProblem.unavailable,
  ProbeRefused(status: 404 || 410) => DownloadProblem.unavailable,
  _ => null,
};

/// For the log: the node that serves the file when it isn't the first
/// one tried, or why there's none. Hosts only, never a query.
String _nodeNote(StreamProbe? probe) => switch (probe) {
  ProbeServed(:final tried) when tried.isNotEmpty =>
    ' node=${Uri.parse(probe.url).host} (503 at '
        '${[for (final t in tried) Uri.parse(t).host].join(", ")})',
  ProbeGone() => ' (503 from every node)',
  ProbeFailed(:final reason) => ' (no probe: $reason)',
  ProbeRefused(:final status) => ' (probe: HTTP $status)',
  _ => '',
};
