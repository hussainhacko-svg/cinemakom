import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _platformChannel = MethodChannel(
  'io.github.sharon_xa.cinemakom/platform',
);

bool _isTv = false;
bool _isAppleTv = false;
bool _hasLiquidGlass = false;
bool _isLowRamDevice = false;

/// Test override for [isTv], mirroring [debugDefaultTargetPlatformOverride].
@visibleForTesting
bool? debugIsTvOverride;

/// Test override for [isAppleTv], mirroring [debugIsTvOverride].
@visibleForTesting
bool? debugIsAppleTvOverride;

/// Test override for [hasLiquidGlass], mirroring [debugIsTvOverride].
@visibleForTesting
bool? debugHasLiquidGlassOverride;

/// Test override for [isLowRamDevice].
@visibleForTesting
bool? debugIsLowRamDeviceOverride;

/// Marks the process as running on Apple TV (tvOS), called once by
/// `lib/main_tvos.dart`. Kept out of `lib/main.dart` so all other platforms
/// stay unchanged.
void markAppleTv() {
  _isAppleTv = true;
}

/// Queries native platform flags once at startup: Android TV (Leanback /
/// television UI mode, docs/TV.md), low-RAM Android devices, and iOS's
/// Liquid Glass.
Future<void> initPlatformInfo() async {
  if (isIos) {
    try {
      _hasLiquidGlass =
          (await _platformChannel.invokeMethod<bool>('hasLiquidGlass')) ??
          false;
    } on Object {
      _hasLiquidGlass = false;
    }
  }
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

/// Keeps the Apple TV display awake during playback via UIKit's
/// `isIdleTimerDisabled` on the platform channel. No-op elsewhere.
Future<void> setAppleTvWakelock({required bool on}) async {
  if (!isAppleTv) return;
  try {
    await _platformChannel.invokeMethod<void>('setWakelock', on);
  } on Object {
    // Platform channel unavailable (tests, simulator without plugin).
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
bool get isDesktop => isLinux || isWindows || isMacOs;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isLinux => defaultTargetPlatform == TargetPlatform.linux && !kIsWeb;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isWindows =>
    defaultTargetPlatform == TargetPlatform.windows && !kIsWeb;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isMacOs => defaultTargetPlatform == TargetPlatform.macOS && !kIsWeb;

/// Phones, tablets and TVs: Android, iOS and iPadOS (and tvOS, which says
/// it's iOS).
@pragma('vm:platform-const-if', !kDebugMode)
bool get isMobile => isAndroid || isIos;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isAndroid =>
    defaultTargetPlatform == TargetPlatform.android && !kIsWeb;

@pragma('vm:platform-const-if', !kDebugMode)
bool get isIos => defaultTargetPlatform == TargetPlatform.iOS && !kIsWeb;

/// Whether the system draws Liquid Glass (iOS 26 and later): the phone's tab
/// bar is made of it there (DESIGN.md §5).
bool get hasLiquidGlass =>
    isIos && (debugHasLiquidGlassOverride ?? _hasLiquidGlass);

/// True when running on Apple TV (tvOS). Always false in the other release
/// builds, as [isTv] is on desktop.
bool get isAppleTv => kDebugMode && debugIsAppleTvOverride != null
    ? debugIsAppleTvOverride!
    : isIos && _isAppleTv;

/// True when running on Android TV / Google TV (`main` then starts the TV UI,
/// `lib/tv`) or on Apple TV (`main_tvos.dart`). Always false on desktop, so
/// that UI isn't in those builds. The phone UI never checks it.
bool get isTv => isAppleTv || isAndroid && (debugIsTvOverride ?? _isTv);

/// Whether offline downloads are supported on this platform. Disabled on
/// Apple TV because tvOS does not guarantee permanent bulk local storage.
bool get supportsDownloads => !isAppleTv;

/// True on touch phones and tablets (Android/iOS excluding Android TV).
bool get isTouchMobile => isMobile && !isTv;
