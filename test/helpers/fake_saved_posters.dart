import 'dart:io';

import 'package:cinemakom/core/storage/saved_posters.dart';

/// Keeps no posters and touches no disk: a widget test's clock never lets
/// real files answer.
class FakeSavedPosters implements SavedPosters {
  final saved = <String>{};

  @override
  Future<File?> find(String url) async => null;

  @override
  Future<void> save(
    String url,
    Future<void> Function(String url, String path) fetch,
  ) async => saved.add(url);

  @override
  Future<int> keepOnly(Iterable<String> urls) async {
    final before = saved.length;
    saved.retainAll(urls.toSet());
    return before - saved.length;
  }
}
