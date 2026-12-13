import 'dart:io';

import 'package:cinemakom/features/details/widgets/poster_viewer.dart';
import 'package:path/path.dart' as p;

/// [PosterFiles] in a temporary folder: the "original" is a few bytes, the
/// save dialog answers [saveTo] (null: the user cancelled).
class FakePosterFiles implements PosterFiles {
  FakePosterFiles({this.saveTo});

  final dir = Directory.systemTemp.createTempSync('poster');

  /// What the save dialog answers.
  String? saveTo;

  /// The URLs asked for and the names the save dialog suggested.
  final asked = <String>[];
  final suggested = <String>[];

  @override
  Future<File> original(String url) async {
    asked.add(url);
    return File(p.join(dir.path, 'original'))..writeAsBytesSync([1, 2, 3]);
  }

  @override
  Future<File> scratch(String name) async => File(p.join(dir.path, name));

  @override
  Future<String?> chooseSaveSpot(
    String name, {
    required String extension,
    required String typeLabel,
    required String confirm,
  }) async {
    suggested.add(name);
    return saveTo;
  }
}
