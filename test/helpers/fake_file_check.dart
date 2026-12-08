import 'dart:async';

import 'package:cinemakom/core/downloads/file_check.dart';

/// Finished-file checks for tests (docs/DOWNLOADS.md §13.2 rule 12): each
/// answers [outcome] at once, or waits for [release] when [hold] is set.
class FakeFileChecks {
  FileCheckOutcome outcome = FileCheckOutcome.verified;
  String how = 'md5';

  /// When set, checks wait until [release].
  bool hold = false;

  /// What each check was asked: the path, size, ETag and md5chksum.
  final calls = <({String path, int? size, String? etag, String? md5})>[];
  final _waiting = <Completer<FileCheckResult>>[];
  int canceled = 0;

  /// Checks still waiting ([hold]).
  int get waiting => _waiting.length;

  /// Answers every waiting check with [outcome].
  void release() {
    for (final c in _waiting) {
      if (!c.isCompleted) c.complete(FileCheckResult(outcome, how));
    }
    _waiting.clear();
  }

  FileCheck start(
    String path, {
    required int? size,
    required String? etag,
    String? md5b64,
    void Function(double fraction)? onProgress,
  }) {
    calls.add((path: path, size: size, etag: etag, md5: md5b64));
    if (!hold) return FileCheck(Future.value(FileCheckResult(outcome, how)));
    final c = Completer<FileCheckResult>();
    _waiting.add(c);
    return FileCheck(c.future, () {
      canceled++;
      _waiting.remove(c);
    });
  }
}
