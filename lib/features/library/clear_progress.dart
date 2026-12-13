import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/library_repository.dart';

/// Forgets how far [p]'s movie or episode was watched, with Undo: it's new
/// again, and Continue watching goes back to what was watched before it.
Future<void> clearProgress(
  BuildContext context,
  WidgetRef ref,
  WatchProgress p,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(libraryRepositoryProvider);
  await library.clearProgress(p.videoId);
  sayWithUndo(messenger, l10n, l10n.progressCleared, () => library.save(p));
}

/// [message] with an Undo. What it's about may be gone from the screen by
/// now, so this takes what it needs from it.
void sayWithUndo(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  String message,
  VoidCallback undo,
) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // One with an action stays until it's dismissed, unless told not to.
        persist: false,
        action: SnackBarAction(label: l10n.undo, onPressed: undo),
      ),
    );
}
