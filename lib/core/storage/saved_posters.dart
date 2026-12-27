import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../platform/app_dirs.dart';

/// The downloads' posters, kept with them in the app's own data folder
/// (docs/OFFLINE.md §4.8): the image cache may drop a poster any time, and
/// without Cinemana it can't be had again. Never in the user's video folder.
///
/// Files are named after their address, so whatever shows that address finds
/// them: the image cache looks here before the network (`image_cache.dart`).
class SavedPosters {
  SavedPosters(this._folder);

  final Future<String> Function() _folder;
  Directory? _dir;

  /// Being written now: not leftovers.
  final _writing = <String>{};

  Future<Directory> _open() async => _dir ??= Directory(await _folder());

  static String _name(String url) => md5.convert(utf8.encode(url)).toString();

  /// [url]'s saved file, if there is one.
  Future<File?> find(String url) async {
    final file = File(p.join((await _open()).path, _name(url)));
    return await file.exists() ? file : null;
  }

  /// Saves [url] with [fetch], which writes it to the path it's given. The
  /// file has its name only once it's whole.
  Future<void> save(
    String url,
    Future<void> Function(String url, String path) fetch,
  ) async {
    final dir = await (await _open()).create(recursive: true);
    final name = _name(url);
    if (!_writing.add(name)) return;
    final part = File(p.join(dir.path, '$name.part'));
    try {
      await fetch(url, part.path);
      if (await part.length() == 0) throw const FileSystemException('empty');
      await part.rename(p.join(dir.path, name));
    } finally {
      _writing.remove(name);
      if (await part.exists()) await part.delete();
    }
  }

  /// Deletes every file but those of [urls]; how many.
  Future<int> keepOnly(Iterable<String> urls) async {
    final dir = await _open();
    if (!await dir.exists()) return 0;
    final keep = {for (final url in urls) _name(url)};
    var gone = 0;
    await for (final file in dir.list(followLinks: false)) {
      final name = p.basenameWithoutExtension(file.path);
      if (file is! File || _writing.contains(name)) continue;
      if (keep.contains(p.basename(file.path))) continue;
      await file.delete();
      gone++;
    }
    return gone;
  }
}

/// In the library's data folder on desktop, the app support folder on
/// Android.
final savedPostersProvider = Provider<SavedPosters>(
  (ref) => SavedPosters(
    () async => p.join(
      AppDirs.current?.data ?? (await getApplicationSupportDirectory()).path,
      'posters',
    ),
  ),
);
