import 'dart:io';

/// `--dart-define=CRASH_TEST=true` only (docs/CRASHES.md §7). In every other
/// build this is `false` at compile time and [crashTestAt] is left out;
/// `tool/check_no_crash_test.sh` checks the published APKs.
const _on = bool.fromEnvironment('CRASH_TEST');

final _wanted =
    '${Process.runSync('getprop', ['debug.cinemakom.crash']).stdout}'
        .trim()
        .split(':');

/// Crashes the app if [step] is the one asked for, with
/// `adb shell setprop debug.cinemakom.crash platform:throw` (or `:signal`, a
/// native crash, `:kill` or `:freeze`). Android's steps are in `CrashTest.kt`.
void crashTestAt(String step) {
  if (!_on || _wanted.first != step) return;
  switch (_wanted.last) {
    // The message stands for private data: no report may hold it.
    case 'throw':
      throw StateError('SECRET-TITLE');
    case 'signal':
      Process.killPid(pid, ProcessSignal.sigsegv);
    case 'kill':
      Process.killPid(pid, ProcessSignal.sigkill);
    // Dart runs on Android's main thread: an ANR once someone taps.
    case 'freeze':
      sleep(const Duration(seconds: 25));
  }
  // The signal ends the app from another thread; go no further.
  sleep(const Duration(seconds: 5));
}
