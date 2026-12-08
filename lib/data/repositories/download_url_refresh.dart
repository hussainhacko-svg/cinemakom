import '../../core/network/api_client.dart';
import 'media_repository.dart';

export '../../core/json/json_utils.dart' show signedUrlExpiry;

// Fresh signed URLs for every run the engine starts by itself: its own
// retries after a dropped connection, a task rescheduled after the app was
// killed, the next run after a system stop. A URL's lifetime is never
// trusted: one fresh from the API can have 39 s left, and expired ones are
// served or refused unpredictably (docs/API.md §3, *Signed URLs over an
// expiry*; docs/DOWNLOADS.md §5.5, §13.2 rule 16). A run that has started
// keeps going past the expiry (the signature is checked once, when the
// request arrives); only a new run needs a valid URL.
//
// background_downloader asks for a new URL through its `Auth` hook, in a
// background isolate on Android: no app state and no plugins, so this is
// pure Dart and builds its own ApiClient.

/// A fresh URL for [videoId] in [quality] (a `VideoSource.label`), or
/// `null` when that quality is gone. Throws when the API can't be reached.
Future<String?> freshDownloadUrl(
  String videoId,
  String quality, {
  ApiClient? api,
}) async {
  final sources = await MediaRepository(api ?? ApiClient())
      .streams(videoId, fresh: true);
  return sources.where((s) => s.label == quality).firstOrNull?.url;
}
