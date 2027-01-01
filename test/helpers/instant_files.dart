import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Real files whose work is done by the time a call returns: `await
/// file.delete()` deletes at once, with the same error if it fails, and its
/// future completes in the next microtask. The operating system answers a
/// real one when it gets to it, which on a busy PC is later than a test
/// waits. Only for tests in fake time (fake_time.dart).
///
/// What isn't here throws [UnimplementedError] instead of quietly going to
/// the disk in its own time: add it when the code needs it.
final class InstantFiles extends IOOverrides {
  @override
  File createFile(String path) => _File(super.createFile(path));

  @override
  Directory createDirectory(String path) =>
      _Directory(super.createDirectory(path));

  @override
  Future<FileStat> stat(String path) async => super.statSync(path);

  @override
  Future<bool> fseIdentical(String path1, String path2) async =>
      super.fseIdenticalSync(path1, path2);

  @override
  Future<FileSystemEntityType> fseGetType(
    String path,
    bool followLinks,
  ) async => super.fseGetTypeSync(path, followLinks);
}

abstract class _Entity<T extends FileSystemEntity> implements FileSystemEntity {
  _Entity(this.real);

  final T real;

  @override
  String get path => real.path;

  @override
  Uri get uri => real.uri;

  @override
  bool get isAbsolute => real.isAbsolute;

  @override
  Directory get parent => Directory(real.parent.path);

  @override
  Future<bool> exists() async => real.existsSync();

  @override
  bool existsSync() => real.existsSync();

  @override
  Future<FileStat> stat() async => real.statSync();

  @override
  FileStat statSync() => real.statSync();

  @override
  void deleteSync({bool recursive = false}) =>
      real.deleteSync(recursive: recursive);

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError(
    '${invocation.memberName}: add it to test/helpers/instant_files.dart',
  );

  @override
  String toString() => real.toString();
}

class _File extends _Entity<File> implements File {
  _File(super.real);

  @override
  File get absolute => _File(real.absolute);

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) async {
    real.createSync(recursive: recursive, exclusive: exclusive);
    return this;
  }

  @override
  void createSync({bool recursive = false, bool exclusive = false}) =>
      real.createSync(recursive: recursive, exclusive: exclusive);

  @override
  Future<File> delete({bool recursive = false}) async {
    real.deleteSync(recursive: recursive);
    return this;
  }

  @override
  Future<File> rename(String newPath) async => renameSync(newPath);

  @override
  File renameSync(String newPath) => _File(real.renameSync(newPath));

  @override
  Future<File> copy(String newPath) async => copySync(newPath);

  @override
  File copySync(String newPath) => _File(real.copySync(newPath));

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      real.openSync(mode: mode);

  @override
  Future<int> length() async => real.lengthSync();

  @override
  int lengthSync() => real.lengthSync();

  @override
  Future<DateTime> lastModified() async => real.lastModifiedSync();

  @override
  DateTime lastModifiedSync() => real.lastModifiedSync();

  @override
  Future<void> setLastModified(DateTime time) async =>
      real.setLastModifiedSync(time);

  @override
  void setLastModifiedSync(DateTime time) => real.setLastModifiedSync(time);

  @override
  Future<Uint8List> readAsBytes() async => real.readAsBytesSync();

  @override
  Uint8List readAsBytesSync() => real.readAsBytesSync();

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async =>
      real.readAsStringSync(encoding: encoding);

  @override
  String readAsStringSync({Encoding encoding = utf8}) =>
      real.readAsStringSync(encoding: encoding);

  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) async {
    writeAsBytesSync(bytes, mode: mode, flush: flush);
    return this;
  }

  @override
  void writeAsBytesSync(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => real.writeAsBytesSync(bytes, mode: mode, flush: flush);

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    writeAsStringSync(contents, mode: mode, encoding: encoding, flush: flush);
    return this;
  }

  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => real.writeAsStringSync(
    contents,
    mode: mode,
    encoding: encoding,
    flush: flush,
  );
}

class _Directory extends _Entity<Directory> implements Directory {
  _Directory(super.real);

  @override
  Directory get absolute => _Directory(real.absolute);

  @override
  Future<Directory> create({bool recursive = false}) async {
    real.createSync(recursive: recursive);
    return this;
  }

  @override
  void createSync({bool recursive = false}) =>
      real.createSync(recursive: recursive);

  @override
  Future<Directory> delete({bool recursive = false}) async {
    real.deleteSync(recursive: recursive);
    return this;
  }

  @override
  Future<Directory> rename(String newPath) async => renameSync(newPath);

  @override
  Directory renameSync(String newPath) => _Directory(real.renameSync(newPath));

  @override
  Directory createTempSync([String? prefix]) =>
      _Directory(real.createTempSync(prefix));

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) async* {
    yield* Stream.fromIterable(
      listSync(recursive: recursive, followLinks: followLinks),
    );
  }

  @override
  List<FileSystemEntity> listSync({
    bool recursive = false,
    bool followLinks = true,
  }) => [
    for (final e in real.listSync(
      recursive: recursive,
      followLinks: followLinks,
    ))
      switch (e) {
        File() => _File(e),
        Directory() => _Directory(e),
        _ => e,
      },
  ];
}
