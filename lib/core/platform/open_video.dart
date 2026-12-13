import 'package:flutter/services.dart';

import '../downloads/downloader.dart';

const _channel = MethodChannel('io.github.sharon_xa.cinemakom/platform');

/// Android: opens the video at [path] in another app, with its [subtitles]
/// (docs/DOWNLOADS.md §13.45). False when no app opened.
Future<bool> openVideo(
  String path, {
  required List<SubtitleFile> subtitles,
  required bool showSubtitles,
  String? title,
}) async {
  try {
    return await _channel.invokeMethod<bool>('openVideo', {
          'path': path,
          'title': title,
          'subtitles': [for (final s in subtitles) s.path],
          'names': [for (final s in subtitles) s.name],
          'showSubtitles': showSubtitles,
        }) ??
        false;
  } on Object {
    return false;
  }
}
