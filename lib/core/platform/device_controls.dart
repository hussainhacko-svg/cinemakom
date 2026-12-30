import 'package:flutter/services.dart';

const _channel = MethodChannel('io.github.sharon_xa.cinemakom/platform');

// A few things of the system's own that used to be packages, which also put
// their Windows and Linux parts into the desktop apps (docs/OPTIMIZATION.md
// Z3). `MainActivity` answers on Android, `DeviceControls.swift` on iOS and
// `MainFlutterWindow.swift` on macOS (only [deviceName]). All of them throw
// elsewhere.

/// The media volume, from 0 to 1.
Future<double> mediaVolume() async =>
    (await _channel.invokeMethod<double>('mediaVolume'))!;

/// Sets the media volume (0 to 1) without the system's own slider.
Future<void> setMediaVolume(double level) =>
    _channel.invokeMethod<void>('setMediaVolume', {'level': level});

/// `OnePlus CPH2423 · Android 15 (API 35)`, `iPhone18,1 · iOS 27.2`.
Future<String?> deviceName() => _channel.invokeMethod<String>('deviceName');

/// The system's share sheet with the text file at [path], from the app's own
/// folders. Throws when it can't open.
Future<void> shareTextFile(String path, {required String subject}) => _channel
    .invokeMethod<void>('shareTextFile', {'path': path, 'subject': subject});
