import 'dart:io' as io;

import 'package:file/file.dart' show File;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import '../platform/app_dirs.dart';

/// The posters' disk cache, for every `CachedNetworkImage` and
/// `CachedNetworkImageProvider`. On desktop it's in the cache folder
/// (`~/.cache/<id>/images`, docs/PACKAGING.md §2), with its index: the
/// package's default is the temp folder, which Linux empties at every
/// reboot (and keeps in RAM on tmpfs) while the index stayed in the data
/// folder. Android keeps the package's default.
BaseCacheManager get appImageCache => _cache ??= _create();

BaseCacheManager? _cache;

/// How many image files the disk cache keeps. The package's default, 200,
/// is far fewer than browsing touches (posters, and the TV's originals), so
/// posters already seen were downloaded again (docs/MEMORY.md M2, item 8).
/// Storage, not RAM: a thumbnail is tens of KB.
const imageCacheFiles = 5000;

/// How many images download at once (the package's default is 10).
const imageFetches = 20;

/// For the memory test, which compares settings in one install: other
/// values for [imageCacheFiles] and [imageFetches], applied by
/// [debugResetImageCache].
int? debugImageCacheFiles;
int? debugImageFetches;

/// Says whether Cinemana can't be reached now, so an image that isn't on the
/// disk fails at once instead of holding one of the [imageFetches] (set by
/// `connectionWatchProvider`, docs/OFFLINE.md §4.2).
bool Function()? imagesAway;

/// A poster kept with its download, looked for before the network (set by
/// `connectionWatchProvider`, docs/OFFLINE.md §4.8).
Future<io.File?> Function(String url)? savedImage;

/// The images fetched from the network since the app started (the memory
/// test's count of downloads).
int get imageDownloads => _downloads;
int _downloads = 0;

/// A new disk cache manager with the debug values (same files on disk).
Future<void> debugResetImageCache() async {
  final old = _cache;
  _cache = null;
  await old?.dispose();
}

BaseCacheManager _create() {
  final dirs = AppDirs.current;
  final files = debugImageCacheFiles ?? imageCacheFiles;
  final fetches = _CountingFileService(
    HttpFileService(
      // On the wrong network a host never answers: the default waits minutes
      httpClient: IOClient(
        io.HttpClient()..connectionTimeout = const Duration(seconds: 10),
      ),
    ),
  )..concurrentFetches = debugImageFetches ?? imageFetches;
  // Android: the package's own key, folder and index, so the posters already
  // cached stay.
  if (dirs == null) {
    return CacheManager(
      Config(
        DefaultCacheManager.key,
        maxNrOfCacheObjects: files,
        fileService: fetches,
      ),
    );
  }
  return CacheManager(
    Config(
      'images',
      maxNrOfCacheObjects: files,
      fileService: fetches,
      repo: JsonCacheInfoRepository.withFile(
        io.File(p.join(dirs.cache, 'images.json')),
      ),
      fileSystem: FolderFileSystem(p.join(dirs.cache, 'images')),
    ),
  );
}

/// Counts what [inner] fetches ([imageDownloads]).
class _CountingFileService extends FileService {
  _CountingFileService(this._inner);

  final FileService _inner;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final saved = await _saved(url);
    if (saved != null) return saved;
    if (imagesAway?.call() ?? false) {
      throw const io.SocketException("Cinemana can't be reached");
    }
    _downloads++;
    return _inner.get(url, headers: headers);
  }

  static Future<FileServiceResponse?> _saved(String url) async {
    try {
      final file = await savedImage?.call(url);
      return file == null ? null : _SavedImage(file, await file.length());
    } on Object {
      // As if there were none
      return null;
    }
  }
}

/// A file on this device, as the cache takes what the network gives.
class _SavedImage implements FileServiceResponse {
  _SavedImage(this._file, this.contentLength);

  final io.File _file;

  @override
  final int contentLength;

  @override
  Stream<List<int>> get content => _file.openRead();

  @override
  int get statusCode => 200;

  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 30));

  @override
  String? get eTag => null;

  @override
  String get fileExtension => '';
}

/// Cache files in [path], created when needed.
class FolderFileSystem implements FileSystem {
  FolderFileSystem(this.path);

  final String path;

  static const _fs = LocalFileSystem();

  @override
  Future<File> createFile(String name) async {
    final dir = _fs.directory(path);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.childFile(name);
  }
}
