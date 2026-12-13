import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/diagnostics/event_log.dart';
import '../../core/platform/background_activity.dart';
import '../../core/storage/preferences.dart';

/// Whether Downloads suggests allowing background activity
/// (docs/DOWNLOADS.md §13.44): only after a download had to wait for the app
/// to be opened, until it's allowed or the user says no, and then never again.
final backgroundHintProvider = NotifierProvider<BackgroundHint, bool>(
  BackgroundHint.new,
);

class BackgroundHint extends Notifier<bool> {
  static const _due = 'due';
  static const _dismissed = 'dismissed';
  static const _none = '';

  PreferenceStore get _store => ref.read(preferenceStoreProvider).requireValue;

  String? get _saved => _store.getString(PreferenceKeys.backgroundHint);

  @override
  bool build() {
    if (_saved != _due) return false;
    // Allowed since? Nothing shows until that's known.
    unawaited(Future.microtask(check));
    return false;
  }

  /// A download cut off behind waited for the app to be opened.
  Future<void> due() async {
    if (_saved == _dismissed) return;
    await _store.setString(PreferenceKeys.backgroundHint, _due);
    await check();
  }

  /// Shows the hint while it's due and the app isn't allowed yet.
  Future<void> check() async {
    if (_saved != _due) return;
    final allowed = await ref.read(backgroundActivityProvider).allowed();
    if (!ref.mounted || _saved != _due) return;
    if (allowed) await _store.setString(PreferenceKeys.backgroundHint, _none);
    if (!ref.mounted) return;
    if (state == allowed) {
      logEvent('downloads', 'background hint ${allowed ? 'gone' : 'shown'}');
    }
    state = !allowed;
  }

  Future<void> openAppInfo() =>
      ref.read(backgroundActivityProvider).openAppInfo();

  Future<void> dismiss() async {
    state = false;
    logEvent('downloads', 'background hint dismissed');
    await _store.setString(PreferenceKeys.backgroundHint, _dismissed);
  }
}
