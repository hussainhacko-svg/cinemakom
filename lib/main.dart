import 'dart:async';
import 'dart:io' show Platform, exit;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app/app.dart';
import 'app/widgets/broken_part.dart';
import 'core/diagnostics/crash_reports.dart';
import 'core/diagnostics/desktop_reports.dart';
import 'core/diagnostics/diagnostics.dart';
import 'core/diagnostics/event_log.dart';
import 'core/diagnostics/start_record.dart';
import 'core/platform/app_dirs.dart';
import 'core/platform/full_screen.dart';
import 'core/platform/image_memory.dart';
import 'core/platform/platform_info.dart';
import 'core/platform/window_memory.dart';
import 'core/player/media_kit_engine.dart';
import 'core/storage/legacy_files.dart';
import 'core/storage/preferences.dart';
import 'features/home/home_providers.dart';
import 'features/recovery/recovery_app.dart';
import 'tv/tv_app.dart';

/// Android passes the start record's path in [args], and whether crash
/// reports are on (docs/CRASHES.md §5.1). Linux passes the path, and
/// `--recovery` when the last two starts ended badly (§6.10).
Future<void> main([List<String> args = const []]) async {
  final record = StartRecord.instance = StartRecord.fromArgs(args);
  final desktop = DesktopReports.of(record.path);
  CrashReports.instance = desktop == null
      ? CrashReports.fromArgs(args)
      : CrashReports.onDesktop(desktop);
  installErrorCapture();
  if (desktop != null && args.contains('--recovery')) {
    // No step: this start mustn't count as one of the app's.
    WidgetsFlutterBinding.ensureInitialized();
    return runApp(RecoveryApp(reports: desktop, version: desktop.version));
  }
  unawaited(desktop?.begin());
  try {
    record.step(StartStep.dart);
    await _start(record);
  } on Object catch (e, stack) {
    // The app will never draw: the next start must know.
    record.failed(e, stack);
    CrashReports.instance.send(e, stack, fatal: true);
    // The window only shows with the first frame: without one the app would
    // stay running, unseen, and keep the next start from opening.
    if (desktop != null) exit(1);
    rethrow;
  }
}

/// Runs one part of the start the app can do without: when it fails, that's
/// recorded and the start goes on.
Future<void> _attempt(String part, FutureOr<void> Function() work) async {
  try {
    await work();
  } on Object catch (e, stack) {
    StartRecord.instance.problem(part, e);
    CrashReports.instance.send(e, stack, handled: true);
    logEvent('error', 'start: $part failed: $e\n$stack', urgent: true);
  }
}

Future<void> _start(StartRecord record) async {
  WidgetsFlutterBinding.ensureInitialized();
  // No automatic provider retries: ApiClient already retries a failed GET
  // once, and the screens show errors with a "Try again" button instead of
  // a loader that silently spins.
  final container = ProviderContainer(retry: noRetry);
  await _attempt('first request', () => _askForHero(container));
  // Not on Android, which plays with ExoPlayer: mpv was loaded there for
  // nothing, and a failure kept the app on its launch screen.
  if (isDesktop) await _attempt('mpv', initMediaKit);
  await _attempt('platform', () {
    record.step(StartStep.platform);
    return initPlatformInfo();
  });
  await _attempt('images', sizeImageCache);
  // Desktop: the XDG folders on Linux, Local AppData on Windows
  // (docs/PACKAGING.md §2). The old log moves before the log opens it.
  await _attempt('dirs', () async {
    record.step(StartStep.dirs);
    await initAppDirs();
    await moveDesktopLogs();
  });
  // The flight recorder (lib/core/diagnostics): errors, freezes and what
  // happened before them, kept on the device for Settings → Help. Not
  // awaited: its header asks for the device's details, and what's logged
  // meanwhile goes in after it.
  unawaited(
    startDiagnostics(
      ui: useTvUi
          ? 'tv'
          : isDesktop
          ? 'desktop'
          : 'phone',
    ),
  );
  if (record.lastStart ?? CrashReports.instance.desktop?.lastStart
      case final last?) {
    logEvent('app', 'last start: $last');
  }
  BrokenPart.install();
  registerFontLicenses();

  // cached_network_image stores its cache index in sqflite, which has no
  // native plugin on Linux/Windows. Route it through the FFI implementation.
  if (isDesktop) {
    await _attempt('image index', () {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });
  }

  // The TV has its own UI (docs/TV.md). On Linux the define shows it in a
  // window the size Android TV draws apps at.
  if (useTvUi && isDesktop) setWindowContentSize(const Size(960, 540));
  // The settings open before the app is built: its first frame is Home, not
  // a splash, and the desktop window comes back as it was before that frame
  // shows it (docs/DESKTOP.md §5.6).
  await _attempt('settings', () async {
    try {
      await container
          .read(appStartupProvider.future)
          .timeout(const Duration(seconds: 2));
    } on TimeoutException {
      // Still opening: the splash waits for them instead of the launch screen.
      rethrow;
    } on Object {
      // The app tries again, and its splash says so.
      container
        ..invalidate(preferenceStoreProvider)
        ..invalidate(appStartupProvider);
      rethrow;
    }
    if (isDesktop && !useTvUi) {
      rememberWindow(container.read(preferenceStoreProvider).requireValue);
    }
  });
  unawaited(tidyLegacyFiles());
  record.step(StartStep.run);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: useTvUi ? const TvApp() : const CinemakomApp(),
    ),
  );
  unawaited(
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
      record.step(StartStep.firstFrame);
      Timer(StartRecord.healthyAfter, () => record.step(StartStep.healthy));
    }),
  );
}

/// Asks for Home's hero before the rest of the start, which then runs while
/// Cinemana answers: that wait was half the time until Home showed content
/// (docs/OPTIMIZATION.md §2.1). It needs no settings, and Home (the phone's
/// and the TV's) finds the request already on its way.
void _askForHero(ProviderContainer container) {
  final asked = container.listen(bannersProvider, (_, _) {});
  // Home holds it from here on, or it goes: the first launch asks for the
  // language before Home.
  Timer(const Duration(minutes: 1), asked.close);
}

/// The bundled fonts' licenses (SIL OFL 1.1), for the app's licenses page.
const fontLicenses = {
  'Big Shoulders Display': 'BigShouldersDisplay-OFL.txt',
  'Reem Kufi': 'ReemKufi-OFL.txt',
  'IBM Plex Sans': 'IBMPlexSans-OFL.txt',
  'IBM Plex Sans Arabic': 'IBMPlexSansArabic-OFL.txt',
};

/// Puts the window back as it was and saves its changes from now on.
void rememberWindow(PreferenceStore store) {
  final window = currentAppWindow();
  if (window == null) return;
  try {
    final memory = WindowMemory(
      window,
      store,
      positions: windowPositionsComeBack(Platform.environment),
      maximizes: !onTilingCompositor(Platform.environment),
    )..restore();
    // The runners show the window with the first frame.
    unawaited(
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
        (_) => Timer(const Duration(milliseconds: 100), () {
          try {
            memory
              ..afterShown()
              ..start();
          } on Object catch (e) {
            logEvent('window', "can't follow the window: $e", urgent: true);
          }
        }),
      ),
    );
  } on Object catch (e) {
    logEvent('window', "can't restore the window: $e", urgent: true);
  }
}

/// For [ProviderScope.retry]: never retry a failed provider.
Duration? noRetry(int retryCount, Object error) => null;

void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final MapEntry(key: family, value: file) in fontLicenses.entries) {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString('assets/fonts/licenses/$file'));
    }
  });
}
