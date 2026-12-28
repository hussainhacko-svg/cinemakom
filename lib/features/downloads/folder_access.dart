import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/media_text.dart';
import '../../core/platform/platform_info.dart';
import '../../data/repositories/downloads_repository.dart';
import '../settings/gallery_flow.dart';

/// The user said no to the folder: playing streams instead and doesn't ask
/// again until the app restarts.
final _declinedProvider = Provider<_Declined>((_) => _Declined());

class _Declined {
  bool value = false;
}

/// Whether the app may open the downloaded files of [videoIds]. After a
/// reinstall Android refuses the old ones (docs/DOWNLOADS.md §5.6b): this
/// explains it, opens Android's folder screen, and says so when the folder
/// wasn't allowed. [quietly] doesn't ask twice in one run, nor complain:
/// there's another way to go on.
Future<bool> allowSavedFiles(
  BuildContext context,
  WidgetRef ref,
  Iterable<String> videoIds, {
  bool quietly = false,
}) async {
  // A TV may have no folder screen: it streams.
  if (!isTouchMobile) return true;
  final repo = ref.read(downloadsRepositoryProvider);
  final declined = ref.read(_declinedProvider);
  var locked = false;
  for (final id in videoIds) {
    if (await repo.isLocked(id)) {
      locked = true;
      break;
    }
  }
  if (!locked) return true;
  if (!context.mounted || (quietly && declined.value)) return false;
  final l10n = AppLocalizations.of(context);
  final folder = context.isolate(downloadFolderLabel);
  final messenger = ScaffoldMessenger.of(context);
  final sure = await explainFolderAccess(
    context,
    l10n.downloadsFolderIntro(folder),
  );
  final change = sure == true
      ? await repo.allowFolder()
      : GalleryChange.cancelled;
  if (change == GalleryChange.done) return true;
  declined.value = true;
  if (!quietly || change == GalleryChange.wrongFolder) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            change == GalleryChange.wrongFolder
                ? l10n.galleryWrongFolder(folder)
                : l10n.downloadsFolderNeeded(folder),
          ),
        ),
      );
  }
  return false;
}
