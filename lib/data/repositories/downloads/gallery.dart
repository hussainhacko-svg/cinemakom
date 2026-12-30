part of '../downloads_repository.dart';

/// Hiding the download folder from the gallery, and the user's grant for it
/// (docs/DOWNLOADS.md §5.6a, §5.6b).
mixin _Gallery on _DownloadsCore {
  /// One `.nomedia` change at a time, in the order they were asked for.
  Future<GalleryChange> _galleryChain = Future.value(GalleryChange.done);

  /// Whether hiding the download folder needs Android's folder screen
  /// first (Android 11 and later, until the user has allowed the folder).
  Future<bool> galleryNeedsAccess() async {
    try {
      final root = await _root();
      if (root.baseDirectory != 'root') return false;
      return await _noMedia.access(root.directory) == 'needed';
    } on Object {
      return false;
    }
  }

  /// Hides the download folder from the gallery, video apps and media
  /// pickers ([hide]), or shows it again (docs/DOWNLOADS.md §5.6a). The
  /// files stay where they are. With [ask], Android's folder screen opens
  /// when the app needs the user's grant. The setting the repository keeps
  /// changes only when this is [GalleryChange.done].
  Future<GalleryChange> setHideFromGallery(
    bool hide, {
    bool ask = false,
  }) async {
    final change = await _applyGallery(hide, ask: ask, logAlways: true);
    if (change == GalleryChange.done) _hideFromGallery = hide;
    return change;
  }

  /// Hidden is checked again, without asking, at each start and before
  /// each finished file is indexed: a folder the user deleted comes back
  /// without its `.nomedia`. Shown is only applied when the user changes
  /// the setting, so the app never removes a `.nomedia` the user put there.
  @override
  Future<void> _keepHidden() async {
    if (_hideFromGallery) await _applyGallery(true);
  }

  /// One change at a time, in the order asked.
  Future<GalleryChange> _applyGallery(
    bool hide, {
    bool ask = false,
    bool logAlways = false,
  }) {
    final next = _galleryChain.then((_) async {
      final what = hide ? 'hide' : 'show';
      try {
        final root = await _root();
        if (root.baseDirectory != 'root') return GalleryChange.done;
        final answer = await _noMedia.set(
          root.directory,
          hidden: hide,
          ask: ask,
        );
        if (logAlways || answer != 'same') _log('gallery $what: $answer');
        return switch (answer) {
          null || 'same' || 'changed' => GalleryChange.done,
          'cancelled' => GalleryChange.cancelled,
          'wrong-folder' => GalleryChange.wrongFolder,
          _ => GalleryChange.failed,
        };
      } on Object catch (e) {
        _log('gallery $what failed: ${e.runtimeType}');
        return GalleryChange.failed;
      }
    });
    _galleryChain = next;
    return next;
  }

  /// Opens Android's folder screen, so the app may open the downloads that
  /// [isLocked] again.
  Future<GalleryChange> allowFolder() async {
    final root = await _root();
    final answer = await _noMedia.ask(root.directory);
    _log('folder asked for: $answer');
    return switch (answer) {
      'changed' => GalleryChange.done,
      'cancelled' => GalleryChange.cancelled,
      'wrong-folder' => GalleryChange.wrongFolder,
      _ => GalleryChange.failed,
    };
  }
}
