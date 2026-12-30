/// What a report may say happened before it: fixed words, never a title, a
/// search, an ID or a path (docs/CRASHES.md §5.3). A detail can only be an
/// enum's name or a number, and `ReportFilter.kt` drops any word it doesn't
/// have.
enum ReportNote {
  /// `AppLifecycleState`.
  app,

  /// [ReportPage].
  page,

  /// `open` or `close`.
  player,

  /// `PlayerPhase`.
  phase,

  /// 1080.
  quality,

  /// The engine said something went wrong.
  engine,

  /// Which attempt.
  recover,

  /// `ReachState`.
  network,

  /// The status of a request that failed: 503.
  http,

  /// `DownloadStatus`.
  download,

  /// MB in use.
  memory,
}

enum ReportPage {
  language,
  home,
  search,
  library,
  downloads,
  settings,
  title,
  list,
  watch,
  log,
  other;

  /// The page at [path], without its ID.
  static ReportPage of(String path) {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.contains('title')) return title;
    if (parts.contains('log')) return log;
    if (parts.any(const {'genre', 'person', 'list', 'saved'}.contains)) {
      return list;
    }
    return switch (parts.firstOrNull) {
      'welcome' => language,
      final first => values.asNameMap()[first] ?? other,
    };
  }
}

/// `player open` and `player close`, `engine error`.
enum ReportWord { open, close, error }

/// `CrashReports.note` for `lib/core/network`, which must not import Flutter:
/// `tool/api_contract_check.dart` runs it with plain `dart run`.
abstract final class ReportNotes {
  /// Set with `CrashReports.instance`. Without it nothing catches crashes,
  /// and there's nothing to note.
  static void Function(ReportNote note, {Enum? what, int? number})? sink;

  static void add(ReportNote note, {Enum? what, int? number}) =>
      sink?.call(note, what: what, number: number);
}
