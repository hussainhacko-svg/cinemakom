import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io' show File;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_providers.dart';
import '../../core/platform/platform_info.dart';
import '../../core/platform/storage_space.dart' show readDocument;
import '../../core/player/av_player_engine.dart';
import '../../core/player/exo_player_engine.dart';
import '../../core/player/media_kit_engine.dart';
import '../../core/player/player_engine.dart';

/// Makes the engine for each player session: ExoPlayer on Android (mpv
/// stuttered there, PLAYER.md §13), native AVPlayer on iOS and Apple TV, and
/// mpv on desktop. Tests override it with a fake.
final playerEngineFactoryProvider = Provider<PlayerEngine Function()>((ref) {
  if (isAndroid || isIos) {
    final loadText = ref.read(subtitleFileProvider);
    return isAndroid
        ? () => ExoPlayerEngine(loadText: loadText)
        : () => AvPlayerEngine(loadText: loadText);
  }
  return MediaKitEngine.new;
});

/// Reads a subtitle file's text, from Cinemana or from disk (a downloaded
/// one, Phase 6). ExoPlayer's engine and the controller ask for the same
/// file at the same moment: they share one request.
final subtitleFileProvider = Provider<Future<String> Function(String url)>((
  ref,
) {
  final api = ref.read(apiClientProvider);
  final loading = <String, Future<String>>{};
  Future<String> load(String url) async {
    try {
      if (url.startsWith('content:')) {
        return _dropBom(utf8.decode(await readDocument(url)));
      }
      return url.startsWith('file:')
          ? _dropBom(await File.fromUri(Uri.parse(url)).readAsString())
          : await api.fetchText(url);
    } finally {
      unawaited(loading.remove(url));
    }
  }

  return (url) => loading[url] ??= load(url);
});

String _dropBom(String text) =>
    text.startsWith('\uFEFF') ? text.substring(1) : text;
