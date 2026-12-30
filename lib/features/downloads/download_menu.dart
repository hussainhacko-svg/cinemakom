import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/navigation.dart';
import '../../app/widgets/choice_picker.dart';
import '../../app/widgets/confirm_dialog.dart';
import '../../app/widgets/context_menu.dart';
import '../../app/widgets/media_text.dart';
import '../../core/diagnostics/event_log.dart';
import '../../core/platform/platform_info.dart';
import '../../data/models/download.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/downloads_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../library/clear_progress.dart';
import 'download_actions.dart';
import 'download_details.dart';
import 'download_flow.dart';
import 'folder_access.dart';
import 'play_or_say.dart';

enum _Action {
  play,
  redownload,
  pause,
  resume,
  showInFolder,
  openWith,
  details,
  clearProgress,
  goToTitle,
  cancel,
  delete,
  remove,
}

/// What can be done with [d]: play, show in folder (desktop) or open with
/// another app (Android), details, its title's page, clear its progress once
/// it was [watched] (even partly), or delete a finished one; Download again or Remove when its file was removed outside the app;
/// pause, resume or try again, details, its title's page, and cancel an
/// unfinished one. Without [titleLink] (a series' own screen, which has one
/// "Go to series" for all its episodes) there's no link to the title's page.
List<Choice<_Action>> _downloadChoices(
  BuildContext context,
  WidgetRef ref,
  Download d, {
  bool titleLink = true,
  bool watched = false,
}) {
  final l10n = AppLocalizations.of(context);
  final missing = ref.read(isDownloadMissingProvider(d.videoId));
  final goToTitle = Choice(
    _Action.goToTitle,
    d.isEpisode ? l10n.downloadGoToSeries : l10n.downloadGoToMovie,
  );
  return [
    if (d.status == DownloadStatus.complete && missing) ...[
      Choice(_Action.redownload, l10n.downloadAgain),
      Choice(_Action.details, l10n.downloadDetails),
      if (titleLink) goToTitle,
      Choice(_Action.remove, l10n.downloadRemove),
    ] else if (d.status == DownloadStatus.complete) ...[
      Choice(_Action.play, l10n.play),
      if (isDesktop) Choice(_Action.showInFolder, l10n.downloadShowInFolder),
      if (isTouchMobile) Choice(_Action.openWith, l10n.downloadOpenWith),
      Choice(_Action.details, l10n.downloadDetails),
      if (titleLink) goToTitle,
      if (watched) Choice(_Action.clearProgress, l10n.clearProgress),
      Choice(_Action.delete, l10n.downloadDelete),
    ] else ...[
      if (d.status == DownloadStatus.running ||
          d.status == DownloadStatus.queued)
        Choice(_Action.pause, l10n.downloadPause)
      // Downloaded and being checked: nothing to pause or resume.
      else if (d.status != DownloadStatus.checking)
        Choice(
          _Action.resume,
          d.status == DownloadStatus.failed
              ? retryLabel(l10n, readRetryKind(ref, d))
              : l10n.downloadResume,
        ),
      Choice(_Action.details, l10n.downloadDetails),
      if (titleLink) goToTitle,
      Choice(_Action.cancel, l10n.downloadCancel),
    ],
  ];
}

/// How far [d]'s video was watched; unreadable counts as not watched.
Future<WatchProgress?> _progressOf(WidgetRef ref, Download d) async {
  try {
    return await ref.read(libraryRepositoryProvider).progress(d.videoId);
  } on Object catch (e) {
    logEvent('menu', "can't read the progress: $e");
    return null;
  }
}

/// [_downloadChoices] in a picker (a long press, the "…" button, a tap on
/// a started download).
Future<void> showDownloadMenu(
  BuildContext context,
  WidgetRef ref,
  Download d, {
  bool titleLink = true,
}) async {
  final watched = await _progressOf(ref, d) != null;
  if (!context.mounted) return;
  final action = await showChoicePicker<_Action?>(
    context,
    title: downloadName(context, d),
    selected: null,
    choices: _downloadChoices(
      context,
      ref,
      d,
      titleLink: titleLink,
      watched: watched,
    ),
  );
  if (!context.mounted || action == null) return;
  await _runDownloadAction(context, ref, d, action);
}

/// The same choices as [showDownloadMenu], for a right-click on desktop
/// (docs/DESKTOP.md §5.7, decision 12).
Future<List<ContextMenuItem>> downloadContextMenu(
  BuildContext context,
  WidgetRef ref,
  Download d, {
  bool titleLink = true,
}) async {
  final watched = await _progressOf(ref, d) != null;
  if (!context.mounted) return const [];
  return [
    for (final c in _downloadChoices(
      context,
      ref,
      d,
      titleLink: titleLink,
      watched: watched,
    ))
      ContextMenuItem(c.label, () {
        if (context.mounted) _runDownloadAction(context, ref, d, c.value);
      }),
  ];
}

Future<void> _runDownloadAction(
  BuildContext context,
  WidgetRef ref,
  Download d,
  _Action action,
) async {
  final l10n = AppLocalizations.of(context);
  final repo = ref.read(downloadsRepositoryProvider);
  switch (action) {
    case _Action.play:
      playOrSay(context, ref, d.request);
    case _Action.redownload:
      await redownloadMissing(context, ref, d);
    case _Action.pause:
      await repo.pause(d.videoId);
    case _Action.resume:
      await resumeDownload(context, ref, d);
    case _Action.showInFolder:
      await showInFolder(await repo.filePath(d));
    case _Action.openWith:
      await openDownloadWith(context, ref, d);
    case _Action.details:
      await showDownloadDetails(context, ref, d);
    case _Action.clearProgress:
      final progress = await _progressOf(ref, d);
      if (progress != null && context.mounted) {
        await clearProgress(context, ref, progress);
      }
    case _Action.goToTitle:
      openTitle(context, d.item);
    case _Action.cancel:
    case _Action.remove:
      final deleted = await repo.delete(d.videoId);
      if (!deleted && context.mounted) sayDownloadsStayed(context, 1);
    case _Action.delete:
      final sure = await showConfirm(
        context,
        title: l10n.downloadDeleteConfirm,
        subject: downloadName(context, d),
        message: l10n.downloadDeleteFile,
        action: l10n.deleteAction,
        keep: l10n.keepIt,
      );
      if (!sure || !context.mounted) return;
      if (!await allowSavedFiles(context, ref, [d.videoId])) return;
      // Also when its row went away meanwhile: the user said yes
      final deleted = await repo.delete(d.videoId);
      if (!deleted && context.mounted) sayDownloadsStayed(context, 1);
  }
}

/// What can be done with a downloaded series' row or poster, all its
/// episodes together: open its page, or delete them.
List<ContextMenuItem> savedSeriesMenu(
  BuildContext context,
  WidgetRef ref,
  Download first,
) {
  final l10n = AppLocalizations.of(context);
  return [
    ContextMenuItem(l10n.downloadGoToSeries, () {
      if (context.mounted) openTitle(context, first.item);
    }),
    ContextMenuItem(l10n.downloadDeleteAll, () {
      if (!context.mounted) return;
      confirmDeleteTitle(
        context,
        ref,
        first.titleId,
        context.titleOf(first.item),
      );
    }),
  ];
}

/// [savedSeriesMenu] in a picker: a long press.
Future<void> showSavedSeriesMenu(
  BuildContext context,
  WidgetRef ref,
  Download first,
) => showMenuPicker(
  context,
  title: context.titleOf(first.item),
  items: savedSeriesMenu(context, ref, first),
);
