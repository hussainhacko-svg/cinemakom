import 'dart:io';

import 'package:file_selector/file_selector.dart' as files;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/media_image.dart';
import '../../../app/widgets/media_text.dart';
import '../../../core/diagnostics/event_log.dart';
import '../../../core/network/api_client.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/storage/image_cache.dart';
import '../../../data/repositories/download_paths.dart';
import '../../../data/repositories/downloads_repository.dart';

/// Opens a title's poster at its original size over the whole window
/// (DESIGN.md §8 Details): pinch or the wheel zooms, Save keeps it. Phones
/// and computers; the TV UI has its own pages.
Future<void> showPosterViewer(
  BuildContext context, {
  required String url,
  required String title,
}) => showGeneralDialog<void>(
  context: context,
  useRootNavigator: true,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: MarqueeColors.night,
  // No fade over an image (DESIGN.md §6).
  transitionDuration: Duration.zero,
  pageBuilder: (_, _, _) => PosterViewer(url: url, title: title),
);

/// What saving a poster needs from outside the app: the original file and,
/// on a computer, where to save it. Tests swap it.
abstract interface class PosterFiles {
  /// The poster at [url] as the host sent it (from the image cache).
  Future<File> original(String url);

  /// A file in the app's temporary folder, for the copy that goes to the
  /// gallery.
  Future<File> scratch(String name);

  /// A computer's save dialog. Null when the user cancels.
  Future<String?> chooseSaveSpot(
    String name, {
    required String extension,
    required String typeLabel,
    required String confirm,
  });
}

final posterFilesProvider = Provider<PosterFiles>((ref) => _PosterFiles());

class _PosterFiles implements PosterFiles {
  @override
  Future<File> original(String url) =>
      appImageCache.getSingleFile(url, headers: ApiClient.defaultHeaders);

  @override
  Future<File> scratch(String name) async {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'poster'),
    );
    await dir.create(recursive: true);
    return File(p.join(dir.path, name));
  }

  @override
  Future<String?> chooseSaveSpot(
    String name, {
    required String extension,
    required String typeLabel,
    required String confirm,
  }) async {
    final to = await files.getSaveLocation(
      suggestedName: name,
      confirmButtonText: confirm,
      acceptedTypeGroups: [
        files.XTypeGroup(label: typeLabel, extensions: [extension]),
      ],
    );
    return to?.path;
  }
}

/// The poster's file type, from its URL: the host serves jpg, jpeg, jfif,
/// png and webp (docs/API.md *Images*).
({String extension, String mimeType}) posterType(String url) {
  final ext = p.extension(Uri.parse(url).path).toLowerCase();
  return switch (ext) {
    '.png' => (extension: 'png', mimeType: 'image/png'),
    '.webp' => (extension: 'webp', mimeType: 'image/webp'),
    _ => (extension: 'jpg', mimeType: 'image/jpeg'),
  };
}

/// The poster full screen, with Close and Save at the top.
class PosterViewer extends ConsumerStatefulWidget {
  const PosterViewer({super.key, required this.url, required this.title});

  final String url;
  final String title;

  @override
  ConsumerState<PosterViewer> createState() => _PosterViewerState();
}

class _PosterViewerState extends ConsumerState<PosterViewer> {
  bool _saving = false;
  String? _message;

  @override
  void dispose() {
    MediaImage.evictFullSize(widget.url);
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final confirm = MaterialLocalizations.of(context).saveButtonLabel;
    final posters = ref.read(posterFilesProvider);
    final downloader = ref.read(downloaderProvider);
    final type = posterType(widget.url);
    final name =
        '${safeFileName(l10n.posterFileName(widget.title), fallback: 'poster')}'
        '.${type.extension}';
    setState(() {
      _saving = true;
      _message = null;
    });
    String? message;
    try {
      final original = await posters.original(widget.url);
      if (isDesktop) {
        final to = await posters.chooseSaveSpot(
          name,
          extension: type.extension,
          typeLabel: l10n.posterImageType,
          confirm: confirm,
        );
        if (to != null) {
          await original.copy(to);
          message = l10n.posterSaved(pathText(p.dirname(to)));
          logEvent('poster', 'saved (${type.extension})');
        }
      } else {
        // The gallery takes the file away: give it a copy, named for it.
        final copy = await original.copy((await posters.scratch(name)).path);
        final saved = await downloader.moveToGallery(
          copy.path,
          mimeType: type.mimeType,
        );
        message = saved == null
            ? l10n.posterSaveFailed
            : l10n.posterSaved('Pictures/Cinemakom');
        logEvent('poster', saved == null ? 'not saved' : 'saved to gallery');
      }
    } on Object catch (e) {
      logEvent('poster', 'save failed: ${e.runtimeType}');
      message = l10n.posterSaveFailed;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final message = _message;
    return Material(
      color: MarqueeColors.night,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                MarqueeSpace.s,
                MarqueeSpace.s,
                MarqueeSpace.l,
                MarqueeSpace.s,
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: MarqueeSpace.s),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.label,
                    ),
                  ),
                  const SizedBox(width: MarqueeSpace.m),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.download),
                    label: Text(l10n.posterSave),
                  ),
                ],
              ),
            ),
            Expanded(
              child: InteractiveViewer(
                maxScale: 5,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MarqueeSpace.l,
                    0,
                    MarqueeSpace.l,
                    MarqueeSpace.l,
                  ),
                  child: SizedBox.expand(
                    child: MediaImage(
                      url: widget.url,
                      fit: BoxFit.contain,
                      fullSize: true,
                    ),
                  ),
                ),
              ),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MarqueeSpace.l,
                  0,
                  MarqueeSpace.l,
                  MarqueeSpace.l,
                ),
                child: Text(
                  context.isolate(message),
                  key: const ValueKey('poster-message'),
                  textAlign: TextAlign.center,
                  style: text.caption,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
