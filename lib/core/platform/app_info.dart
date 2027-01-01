import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'device_controls.dart';

/// The app's version and the device, for bug reports and the log header.
typedef AppInfo = ({String version, String device});

/// `1.4.0 (12)` and `OnePlus CPH2423 · Android 15`. Never throws: what
/// can't be read says so.
Future<AppInfo> readAppInfo() async {
  var version = '?';
  try {
    final package = await PackageInfo.fromPlatform();
    version = package.buildNumber.isEmpty
        ? package.version
        : '${package.version} (${package.buildNumber})';
  } on Object {
    // Unknown version.
  }
  var device = Platform.operatingSystem;
  try {
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      device = await deviceName() ?? device;
    } else if (Platform.isLinux) {
      device = linuxName(await _osRelease()) ?? device;
    } else if (Platform.isWindows) {
      device = windowsName(Platform.operatingSystemVersion);
    }
  } on Object {
    // The platform's name is enough.
  }
  return (version: version, device: device);
}

/// `/etc/os-release`, or where it's kept when a system has none there.
Future<String> _osRelease() async {
  final etc = File('/etc/os-release');
  return (await etc.exists() ? etc : File('/usr/lib/os-release'))
      .readAsString();
}

/// The system's full name in an os-release file: `Ubuntu 24.04.1 LTS`.
@visibleForTesting
String? linuxName(String osRelease) => RegExp(
  '^PRETTY_NAME=(["\']?)(.+)\\1\\s*\$',
  multiLine: true,
).firstMatch(osRelease)?[2];

/// Dart says `"Windows 10 Pro" 10.0 (Build 26200)`, on Windows 11 too: the
/// name it reads in the registry never changed. Builds from 22000 are 11.
@visibleForTesting
String windowsName(String version) {
  final name = version.replaceAll('"', '');
  final build = RegExp(r'Build (\d+)').firstMatch(name)?[1];
  return build != null && int.parse(build) >= 22000
      ? name.replaceFirst('Windows 10', 'Windows 11')
      : name;
}
