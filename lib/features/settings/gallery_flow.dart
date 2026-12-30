import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/media_text.dart';
import '../../core/storage/preferences.dart';
import '../../data/repositories/downloads_repository.dart';

/// Where downloads go on Android phones and tablets, as the user sees it.
const downloadFolderLabel = 'Movies/Cinemakom';

/// Settings → Downloads → Gallery and video apps (docs/DOWNLOADS.md §5.6a).
/// Hides or shows the download folder; where Android needs the user's
/// grant for the folder first, says why and opens Android's folder screen.
/// The choice is saved only once the folder is as asked; otherwise a
/// message says what went wrong and the setting stays as it was.
Future<void> changeDownloadsInGallery(
  BuildContext context,
  WidgetRef ref,
  DownloadsInGallery value,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final folder = context.isolate(downloadFolderLabel);
  final repo = ref.read(downloadsRepositoryProvider);
  final hide = value == DownloadsInGallery.hide;
  if (await repo.galleryNeedsAccess()) {
    if (!context.mounted) return;
    final intro = l10n.galleryAccessIntro(folder);
    if (await explainFolderAccess(context, intro) != true) return;
  }
  final change = await repo.setHideFromGallery(hide, ask: true);
  if (change == GalleryChange.done) {
    await ref.read(settingsProvider.notifier).setDownloadsInGallery(value);
    return;
  }
  final message = switch (change) {
    GalleryChange.cancelled =>
      hide ? l10n.galleryNotAllowed : l10n.galleryStillHidden,
    GalleryChange.wrongFolder => l10n.galleryWrongFolder(folder),
    _ => hide ? l10n.galleryHideFailed : l10n.galleryShowFailed,
  };
  // Try again walks through the steps once more: the easy way back for
  // someone who left the folder screen or opened a folder in it.
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: l10n.retry,
          onPressed: () {
            if (context.mounted) {
              changeDownloadsInGallery(context, ref, value);
            }
          },
        ),
      ),
    );
}

/// Says why Android's folder screen comes next and walks through it in
/// three short steps, each Android button drawn the way it looks there
/// ("USE THIS FOLDER", "ALLOW"), so nobody has to read a paragraph.
/// [intro] is the reason, and leads to the steps.
Future<bool?> explainFolderAccess(BuildContext context, String intro) {
  final l10n = AppLocalizations.of(context);
  final text = MarqueeText.of(context);
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: context.palette.booth,
      title: Text(l10n.galleryAccessTitle, style: text.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(intro, style: text.body),
            const SizedBox(height: MarqueeSpace.l),
            _Step(number: 1, text: l10n.galleryAccessStepStay),
            _Step(
              number: 2,
              text: l10n.galleryAccessStepUse,
              button: l10n.galleryAccessUseFolderButton,
            ),
            _Step(
              number: 3,
              text: l10n.galleryAccessStepAllow,
              button: l10n.galleryAccessAllowButton,
            ),
            const SizedBox(height: MarqueeSpace.xs),
            Text(l10n.galleryAccessOnce, style: text.caption),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.galleryAccessNotNow),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.continueAction),
        ),
      ],
    ),
  );
}

/// One numbered step; [button] is Android's button to tap, shown as a
/// button-shaped label under the text.
class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text, this.button});

  final int number;
  final String text;
  final String? button;

  @override
  Widget build(BuildContext context) {
    final style = MarqueeText.of(context);
    final button = this.button;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: MarqueeSpace.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.palette.bulbFill,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: style.label.copyWith(color: context.palette.onBulb),
              textScaler: TextScaler.noScaling,
            ),
          ),
          const SizedBox(width: MarqueeSpace.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: style.body.copyWith(color: context.palette.cream),
                ),
                if (button != null) ...[
                  const SizedBox(height: MarqueeSpace.xs),
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: MarqueeSpace.m,
                      vertical: MarqueeSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: context.palette.velvet,
                      borderRadius: const BorderRadius.all(MarqueeRadius.thumb),
                    ),
                    child: Text(
                      button,
                      style: style.label.copyWith(color: context.palette.cream),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
