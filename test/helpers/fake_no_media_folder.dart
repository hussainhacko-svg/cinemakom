import 'dart:io';

import 'package:cinemakom/core/platform/storage_space.dart';
import 'package:path/path.dart' as p;

/// Does to the folder what the Android side does (NoMedia.kt). With
/// [granted] false it is Android 11 or later before the user allowed the
/// folder: a change goes through only when [set] may ask and Android's
/// folder screen gives [answer].
class FakeNoMediaFolder implements NoMediaFolder {
  bool granted = true;

  /// What the folder screen answers: `granted` lets the change through;
  /// `cancelled` and `wrong-folder` don't.
  String answer = 'granted';

  /// Every change asked for, as (folder, hidden).
  final calls = <(String, bool)>[];

  /// How many times the folder screen opened.
  int asked = 0;

  /// Files from before a reinstall: Android refuses them until [granted],
  /// and then opens them as documents.
  final old = <String>{};

  /// What [delete] deleted.
  final deleted = <String>[];

  @override
  Future<Uri?> linkTo(String path) async => !old.contains(path)
      ? Uri.file(path)
      : granted
      ? Uri.parse('content://downloads/${p.basename(path)}')
      : null;

  @override
  Future<String?> ask(String dir) async {
    asked++;
    if (answer != 'granted') return answer;
    granted = true;
    return 'changed';
  }

  @override
  Future<bool?> delete(String path) async {
    if (!granted) return false;
    if (File(path).existsSync()) File(path).deleteSync();
    deleted.add(path);
    return true;
  }

  @override
  Future<String?> access(String dir) async => granted ? 'granted' : 'needed';

  @override
  Future<String?> set(
    String dir, {
    required bool hidden,
    bool ask = false,
  }) async {
    calls.add((dir, hidden));
    final marker = File(p.join(dir, '.nomedia'));
    // As on Android 11+: without the grant, a missing `.nomedia` can't be
    // trusted, so Show needs the grant too.
    if (marker.existsSync() == hidden && (hidden || granted)) return 'same';
    if (!granted) {
      if (!ask) return 'needs-access';
      asked++;
      if (answer != 'granted') return answer;
      granted = true;
      if (marker.existsSync() == hidden) return 'same';
    }
    hidden ? marker.createSync(recursive: true) : marker.deleteSync();
    return 'changed';
  }
}
