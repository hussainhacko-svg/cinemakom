import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _platformChannel = MethodChannel(
  'io.github.sharon_xa.cinemakom/platform',
);

bool _isTv = false;
bool _isLowRamDevice = false;

/// Test override for [isTv], mirroring [debugDefaultTargetPlatformOverride].
@visibleForTesting
bool? debugIsTvOverride;

/// Test override for [isLowRamDevice].
@visibleForTesting
bool? debugIsLowRamDeviceOverride;

/// Queries native platform flags once at startup: Android TV (Leanback /
/// television UI mode, docs/TV.md) and a low-RAM device.
Future<void> initPlatformInfo() async {
  if (!isAndroid) {
    _isTv = false;
    return;
  }
  // Side by side: the app's start waits for both.
  final (tv, lowRam) = await (
    _askPlatform('isTv'),
    _askPlatform('isLowRamDevice'),
  ).wait;
  _isTv = tv;
  _isLowRamDevice = lowRam;
}

Future<bool> _askPlatform(String method) async {
  try {
    return (await _platformChannel.invokeMethod<bool>(method)) ?? false;
  } on Object {
    return false;
  }
}

/// An Android Go class device (`ActivityManager.isLowRamDevice`, about
/// 2 GB or less): heavy effects stay off there.
bool get isLowRamDevice =>
    (debugIsLowRamDeviceOverride ?? _isLowRamDevice) && isAndroid;

/// Platform checks used across the app. Use these instead of `dart:io`
/// `Platform` so the logic stays testable via [debugDefaultTargetPlatformOverride]
/// and [debugIsTvOverride].
///
/// The pragma makes them constants in release and profile builds, so code
/// behind `if (isDesktop)` isn't in the APK, nor Android's in the desktop
/// apps (docs/OPTIMIZATION.md Z3). Such a getter may only use constants and
/// others like it.
@pragma('vm:platform-const-if', !kDebugMode)
bool get isDesktop => isLinux || isWindows;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isLinux => defaultTargetPlatform == TargetPlatform.linux && !kIsWeb;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isWindows =>
    defaultTargetPlatform == TargetPlatform.windows && !kIsWeb;

/// Phones, tablets and TVs: only Android (no Apple platforms, decision
/// 2026-11-22).
@pragma('vm:platform-const-if', !kDebugMode)
bool get isMobile => isAndroid;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isAndroid =>
    defaultTargetPlatform == TargetPlatform.android && !kIsWeb;

/// True when running on Android TV / Google TV. Always false on desktop, so
/// the TV UI isn't in those builds unless [forceTvUi].
bool get isTv => isAndroid && (debugIsTvOverride ?? _isTv);

/// `--dart-define=CINEMAKOM_TV=true` shows the TV UI on any platform, so it
/// can be built and tested on Linux (docs/TV.md §4.1).
const forceTvUi = bool.fromEnvironment('CINEMAKOM_TV');

/// Whether `main` starts the TV UI (`lib/tv`) instead of the phone and
/// desktop one. Only `main` reads it: the phone UI never checks for TV.
bool get useTvUi => forceTvUi || isTv;

/// True on touch phones and tablets (Android, not Android TV).
bool get isTouchMobile => isMobile && !isTv;
