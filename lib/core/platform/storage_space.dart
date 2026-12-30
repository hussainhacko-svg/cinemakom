import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import 'platform_info.dart';

const _channel = MethodChannel('io.github.sharon_xa.cinemakom/platform');

/// The free bytes on the disk holding [path] (the nearest folder of it that
/// exists, as a download folder may not be made yet), or `null` where it
/// can't be read: the space checks before a download, a resume and a
/// quality switch (docs/DOWNLOADS.md §4 rule 10), the TV's download panel
/// and the Downloads screen's storage line. Android asks the platform; Linux
/// and Windows ask the system directly (they had no check at all until
/// 2026-12-10, docs/DOWNLOADS.md §13.23).
Future<int?> freeBytes(String path) async {
  if (isAndroid) {
    try {
      return await _channel.invokeMethod<int>('freeBytes', {'path': path});
    } on Object {
      return null;
    }
  }
  try {
    final dir = _existing(path);
    if (dir == null) return null;
    if (Platform.isLinux) return _linuxFreeBytes(dir);
    if (Platform.isMacOS || Platform.isIOS) return _darwinFreeBytes(dir);
    if (Platform.isWindows) return _windowsFreeBytes(dir);
  } on Object {
    // Unknown is safe: the checks then let the download go ahead.
  }
  return null;
}

/// [path], or its nearest parent that exists.
String? _existing(String path) {
  var dir = Directory(path).absolute;
  while (!dir.existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
  return dir.path;
}

typedef _StatvfsC = Int32 Function(Pointer<Utf8> path, Pointer<Uint8> buf);
typedef _Statvfs = int Function(Pointer<Utf8> path, Pointer<Uint8> buf);

/// glibc's `statvfs` on a 64-bit Linux: `f_frsize` at byte 8 and `f_bavail`
/// (the blocks free to an ordinary user) at byte 32, both 64-bit.
int? _linuxFreeBytes(String dir) {
  if (sizeOf<IntPtr>() != 8) return null;
  final statvfs = DynamicLibrary.process().lookupFunction<_StatvfsC, _Statvfs>(
    'statvfs',
  );
  final cPath = dir.toNativeUtf8();
  final buf = calloc<Uint8>(256);
  try {
    if (statvfs(cPath, buf) != 0) return null;
    final fields = buf.cast<Uint64>();
    return fields[1] * fields[4];
  } finally {
    calloc
      ..free(cPath)
      ..free(buf);
  }
}

/// Darwin's `statvfs` on 64-bit macOS / iOS: `f_frsize` is an unsigned long
/// at byte 8 (64-bit) and `f_bavail` is a `fsblkcnt_t` (`unsigned int`,
/// 32-bit) at byte 24.
int? _darwinFreeBytes(String dir) {
  if (sizeOf<IntPtr>() != 8) return null;
  final statvfs = DynamicLibrary.process().lookupFunction<_StatvfsC, _Statvfs>(
    'statvfs',
  );
  final cPath = dir.toNativeUtf8();
  final buf = calloc<Uint8>(256);
  try {
    if (statvfs(cPath, buf) != 0) return null;
    final frsize = buf.cast<Uint64>()[1];
    final bavail = buf.cast<Uint32>()[6];
    return frsize * bavail;
  } finally {
    calloc
      ..free(cPath)
      ..free(buf);
  }
}

typedef _FreeSpaceC = Int32 Function(
  Pointer<Utf16> dir,
  Pointer<Uint64> available,
  Pointer<Uint64> total,
  Pointer<Uint64> totalFree,
);
typedef _FreeSpace = int Function(
  Pointer<Utf16> dir,
  Pointer<Uint64> available,
  Pointer<Uint64> total,
  Pointer<Uint64> totalFree,
);

/// Windows' `GetDiskFreeSpaceExW`: the bytes free to this user.
int? _windowsFreeBytes(String dir) {
  final getFree = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<_FreeSpaceC, _FreeSpace>('GetDiskFreeSpaceExW');
  final wPath = dir.toNativeUtf16();
  final sizes = calloc<Uint64>(3);
  try {
    if (getFree(wPath, sizes, sizes + 1, sizes + 2) == 0) return null;
    return sizes[0];
  } finally {
    calloc
      ..free(wPath)
      ..free(sizes);
  }
}

/// Android API level (`Build.VERSION.SDK_INT`), or `null` off Android.
Future<int?> androidSdkInt() async {
  if (!isAndroid) return null;
  try {
    return await _channel.invokeMethod<int>('sdkInt');
  } on Object {
    return null;
  }
}

/// Public `Movies/Cinemakom` folder on Android, or `null` off Android.
Future<String?> androidPublicMoviesDir() async {
  if (!isAndroid) return null;
  try {
    return await _channel.invokeMethod<String>('publicMoviesDir');
  } on Object {
    return null;
  }
}

/// Whether the app can write to public `Movies/` on Android (always true on
/// API 29+, checks `WRITE_EXTERNAL_STORAGE` on API 26–28).
Future<bool> hasLegacyStoragePermission() async {
  if (!isAndroid) return false;
  try {
    return await _channel.invokeMethod<bool>('hasLegacyStoragePermission') ??
        false;
  } on Object {
    return false;
  }
}

/// Asks Android's MediaScanner to index a newly finished video file so file
/// managers, video players and the gallery see it immediately.
Future<void> scanMediaFile(String path) async {
  if (!isAndroid) return;
  try {
    await _channel.invokeMethod<void>('scanFile', {'path': path});
  } on Object {
    // Best effort.
  }
}

/// The bytes of a document the user's folder grant opens (a `content:` link
/// from [NoMediaFolder.linkTo]).
Future<Uint8List> readDocument(String uri) async =>
    await _channel.invokeMethod<Uint8List>('readDocument', {'uri': uri}) ??
    (throw const FileSystemException('the document could not be read'));

/// The download folder's `.nomedia` file on Android, which keeps the
/// folder out of the gallery, video apps and media pickers
/// (docs/DOWNLOADS.md §5.6a). From Android 11 the app may only write it
/// with the user's grant for the folder, asked on Android's folder screen.
/// Tests stand in for it.
class NoMediaFolder {
  const NoMediaFolder();

  /// `direct` (the app writes the folder itself), `granted` (the user let
  /// it), `needed` (Android's folder screen must ask first); `null` off
  /// Android or when the platform can't answer.
  Future<String?> access(String dir) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('noMediaAccess', {
        'path': dir,
      });
    } on Object {
      return null;
    }
  }

  /// Adds ([hidden]) or removes `.nomedia` in [dir] and has MediaScanner
  /// look at the folder again. With [ask], opens Android's folder screen
  /// when the grant is missing. Answers `same`, `changed`, `needs-access`,
  /// `cancelled`, `wrong-folder` or `failed: …`; `null` off Android.
  Future<String?> set(
    String dir, {
    required bool hidden,
    bool ask = false,
  }) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('setNoMedia', {
        'path': dir,
        'hidden': hidden,
        'ask': ask,
      });
    } on Object catch (e) {
      return 'failed: ${e.runtimeType}';
    }
  }

  /// How the app may open the file at [path]: its own link, a document's
  /// through the user's grant for the folder, or `null` when Android refuses
  /// (a download from before a reinstall, docs/DOWNLOADS.md §5.6b).
  Future<Uri?> linkTo(String path) async {
    if (!isAndroid) return Uri.file(path);
    try {
      final access = await _channel.invokeMethod<String>('fileAccess', {
        'path': path,
      });
      return switch (access) {
        'denied' => null,
        final a? when a.startsWith('content:') => Uri.parse(a),
        _ => Uri.file(path),
      };
    } on Object {
      return Uri.file(path);
    }
  }

  /// Opens Android's folder screen for [dir]. Answers `changed` once it's
  /// allowed, `cancelled`, `wrong-folder` or `failed: …`; `null` off Android.
  Future<String?> ask(String dir) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('askForFolder', {'path': dir});
    } on Object catch (e) {
      return 'failed: ${e.runtimeType}';
    }
  }

  /// Deletes the file at [path] through the grant. False when it's still
  /// there; `null` off Android.
  Future<bool?> delete(String path) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('deleteFile', {
            'path': path,
          }) ==
          'changed';
    } on Object {
      return false;
    }
  }
}
