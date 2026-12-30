import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/choice_picker.dart';
import '../../app/widgets/confirm_dialog.dart';
import '../../app/widgets/error_view.dart';
import '../../app/widgets/media_text.dart';
import '../../app/widgets/say.dart';
import '../../core/network/reachability_providers.dart';
import '../../core/storage/preferences.dart';
import '../../data/models/download.dart';
import '../../data/models/media_item.dart';
import '../../data/models/playback_models.dart';
import '../../data/repositories/downloads_repository.dart';
import '../player/quality.dart';
import 'download_flow.dart';
import 'folder_access.dart';
import 'play_or_say.dart';

/// Asks for a quality (with file sizes, the Settings quality preselected)
/// and downloads [item], or its [episode]. Returns when it is queued.
Future<void> startDownload(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  Episode? episode,
}) async {
  final l10n = AppLocalizations.of(context);
  final DownloadOffer? offer;
  try {
    offer = await downloadOffer(ref, episode?.id ?? item.id);
  } on Object catch (e) {
    if (context.mounted) say(context, errorMessage(l10n, e));
    return;
  }
  if (!context.mounted) return;
  if (offer == null) {
    say(context, l10n.downloadProblemUnavailable);
    return;
  }
  final picked = await showChoicePicker<DownloadChoice>(
    context,
    title: l10n.downloadQualityTitle,
    selected: offer.preferred,
    choices: [
      for (final c in offer.choices)
        Choice(
          c,
          c.bytes == null
              ? qualityChipLabel(c.source)
              : l10n.downloadChoice(
                  context.isolate(qualityChipLabel(c.source)),
                  context.isolate(formatBytes(l10n, c.bytes!)),
                ),
        ),
    ],
  );
  if (picked == null || !context.mounted) return;
  final free = await ref.read(downloadFreeSpaceProvider)();
  if (!context.mounted) return;
  final deficit = downloadSpaceDeficit(
    picked.bytes,
    free,
    joinBytes: downloadJoinBytes(ref, picked.bytes),
  );
  if (deficit > 0) {
    say(context, l10n.downloadSpaceNeeded(formatBytes(l10n, deficit)));
    return;
  }
  try {
    await queueDownload(ref, item, picked, episode: episode);
    if (context.mounted) say(context, l10n.downloadAdded);
  } on Object {
    if (context.mounted) say(context, l10n.downloadStartFailed);
  }
}

/// Downloads every episode of [season] that isn't on the device yet, in a
/// quality picked once (sizes from its first episode).
Future<void> startSeasonDownload(
  BuildContext context,
  WidgetRef ref,
  MediaItem series,
  List<Episode> season,
) async {
  if (season.isEmpty) return;
  final l10n = AppLocalizations.of(context);
  final DownloadOffer? offer;
  try {
    offer = await downloadOffer(ref, season.first.id);
  } on Object catch (e) {
    if (context.mounted) say(context, errorMessage(l10n, e));
    return;
  }
  if (!context.mounted || offer == null) return;
  final picked = await showChoicePicker<DownloadChoice>(
    context,
    title: l10n.downloadQualityTitle,
    selected: offer.preferred,
    choices: [
      for (final c in offer.choices)
        Choice(
          c,
          c.bytes == null
              ? qualityChipLabel(c.source)
              : l10n.downloadChoiceEach(
                  context.isolate(qualityChipLabel(c.source)),
                  context.isolate(formatBytes(l10n, c.bytes!)),
                ),
        ),
    ],
  );
  if (picked == null || !context.mounted) return;
  // Rule 10 for the whole season: every episode still to download, at about
  // the first one's size.
  final count = seasonEpisodesToQueue(ref, season);
  final free = await ref.read(downloadFreeSpaceProvider)();
  if (!context.mounted) return;
  final deficit = downloadSpaceDeficit(
    picked.bytes == null ? null : picked.bytes! * count,
    free,
    joinBytes: downloadJoinBytes(ref, picked.bytes),
  );
  if (deficit > 0) {
    say(context, l10n.downloadSpaceNeeded(formatBytes(l10n, deficit)));
    return;
  }
  final queued = await queueSeason(ref, series, season, picked);
  if (context.mounted) say(context, l10n.downloadSeasonQueued(queued));
}

/// Resumes or retries [d], when the rest of it fits (rule 10). If the
/// stored quality is no longer offered by the server, asks the user before
/// switching quality and starting over (docs/DOWNLOADS.md §5.5).
Future<void> resumeDownload(
  BuildContext context,
  WidgetRef ref,
  Download d,
) async {
  final l10n = AppLocalizations.of(context);
  final repo = ref.read(downloadsRepositoryProvider);
  if (!await _fits(context, ref, d)) return;
  final outcome = await repo.resume(d.videoId);
  if (!context.mounted) return;
  switch (outcome) {
    case ResumeQualityGone(:final previousQuality, :final fallback):
      if (await _confirmSwitch(context, ref, d, previousQuality, fallback) &&
          context.mounted) {
        await repo.resume(d.videoId, switchTo: fallback);
      }
    case ResumeStarted(startedOver: true):
      say(context, l10n.downloadStartedOver);
    // It waits, and goes on by itself when Cinemana is back
    case ResumeFailed() when ref.read(reachProvider).isAway:
      sayAway(context, ref);
    case ResumeStarted() || ResumeFailed():
      break;
  }
}

/// Downloads again a finished download whose file was removed outside the
/// app (§5.8), asking first when its quality is gone. Until it starts, the
/// row stays as it was.
Future<void> redownloadMissing(
  BuildContext context,
  WidgetRef ref,
  Download d,
) async {
  final l10n = AppLocalizations.of(context);
  final repo = ref.read(downloadsRepositoryProvider);
  if (!await _fits(context, ref, d)) return;
  final outcome = await repo.redownload(d.videoId);
  if (!context.mounted) return;
  switch (outcome) {
    case ResumeQualityGone(:final previousQuality, :final fallback):
      if (await _confirmSwitch(context, ref, d, previousQuality, fallback) &&
          context.mounted) {
        await repo.redownload(d.videoId, switchTo: fallback);
      }
    case ResumeFailed() when ref.read(reachProvider).isAway:
      sayAway(context, ref);
    case ResumeFailed(:final problem?):
      say(context, problemText(l10n, problem));
    case ResumeStarted() || ResumeFailed():
      break;
  }
}

/// Whether what [d] still needs fits on the disk (another quality's
/// [bytes] when given); says how much is missing when it doesn't.
Future<bool> _fits(
  BuildContext context,
  WidgetRef ref,
  Download d, {
  int? bytes,
}) async {
  final deficit = await downloadSpaceShortfall(ref, d, bytes: bytes);
  if (deficit <= 0) return true;
  if (context.mounted) {
    final l10n = AppLocalizations.of(context);
    say(context, l10n.downloadSpaceNeeded(formatBytes(l10n, deficit)));
  }
  return false;
}

/// Asks before switching [d] to [fallback] (starting over), and checks the
/// new quality fits.
Future<bool> _confirmSwitch(
  BuildContext context,
  WidgetRef ref,
  Download d,
  String previousQuality,
  VideoSource fallback,
) async {
  final l10n = AppLocalizations.of(context);
  final sure = await showConfirm(
    context,
    title: l10n.downloadQualityGoneTitle(previousQuality),
    subject: downloadName(context, d),
    action: l10n.downloadSwitchQuality(qualityChipLabel(fallback)),
    keep: l10n.keepIt,
  );
  if (!sure || !context.mounted) return false;
  final bytes = await ref.read(downloadsRepositoryProvider).sizeOf(fallback);
  if (!context.mounted) return false;
  return _fits(context, ref, d, bytes: bytes);
}

/// Hands [d]'s finished file to another app (Android's "Open with"), and
/// says so when no app can open it.
Future<void> openDownloadWith(
  BuildContext context,
  WidgetRef ref,
  Download d,
) async {
  final l10n = AppLocalizations.of(context);
  if (!await allowSavedFiles(context, ref, [d.videoId])) return;
  if (!context.mounted) return;
  final opened = await ref
      .read(downloadsRepositoryProvider)
      .openWith(
        d,
        title: downloadName(context, d),
        preferred: switch (ref.read(settingsProvider).defaultSubtitle) {
          SubtitlePreference.arabic => 'ar',
          SubtitlePreference.english => 'en',
          SubtitlePreference.off => null,
        },
        nameOf: (language) =>
            language == 'ar' ? l10n.subtitleArabic : l10n.subtitleEnglish,
      );
  if (!opened && context.mounted) {
    say(context, AppLocalizations.of(context).downloadOpenWithFailed);
  }
}

/// Opens the folder containing [filePath] in the desktop file manager
/// (docs/DOWNLOADS.md §5.6, §5.10).
Future<void> showInFolder(String filePath) async {
  try {
    await launchUrl(Uri.directory(p.dirname(filePath)));
  } on Object {
    // Best effort on desktop.
  }
}

/// Asks before throwing away an unfinished download, then cancels it.
Future<void> confirmCancel(
  BuildContext context,
  WidgetRef ref,
  Download d,
) async {
  final l10n = AppLocalizations.of(context);
  final repo = ref.read(downloadsRepositoryProvider);
  final sure = await showConfirm(
    context,
    title: l10n.downloadCancelQuestion,
    subject: downloadName(context, d),
    message: l10n.downloadCancelLost,
    action: l10n.downloadCancel,
    keep: l10n.keepDownloading,
  );
  if (!sure) return;
  final deleted = await repo.cancel(d.videoId);
  if (!deleted && context.mounted) sayDownloadsStayed(context, 1);
}

/// Asks, then deletes every downloaded episode of [titleId]. True when
/// none is left.
Future<bool> confirmDeleteTitle(
  BuildContext context,
  WidgetRef ref,
  String titleId,
  String title,
) async {
  final l10n = AppLocalizations.of(context);
  final sure = await showConfirm(
    context,
    title: l10n.downloadDeleteAllQuestion,
    subject: title,
    action: l10n.deleteAction,
    keep: l10n.keepIt,
  );
  if (!sure || !context.mounted) return false;
  final repo = ref.read(downloadsRepositoryProvider);
  final ids = [
    for (final d in ref.read(downloadsProvider).value ?? const <Download>[])
      if (d.titleId == titleId) d.videoId,
  ];
  if (!await allowSavedFiles(context, ref, ids)) return false;
  final stayed = await repo.deleteTitle(titleId);
  if (context.mounted) sayDownloadsStayed(context, stayed);
  return stayed == 0;
}

/// Asks, then deletes [episodes], one season's finished downloads.
Future<void> confirmDeleteSeason(
  BuildContext context,
  WidgetRef ref,
  List<Download> episodes,
) async {
  final l10n = AppLocalizations.of(context);
  final first = episodes.first;
  final sure = await showConfirm(
    context,
    title: l10n.downloadDeleteSeasonQuestion(first.season!),
    subject: context.titleOf(first.item),
    message: downloadsSummary(context, episodes),
    action: l10n.deleteAction,
    keep: l10n.keepIt,
  );
  if (!sure || !context.mounted) return;
  final repo = ref.read(downloadsRepositoryProvider);
  final ids = [for (final d in episodes) d.videoId];
  if (!await allowSavedFiles(context, ref, ids)) return;
  final stayed = await repo.deleteEach(ids);
  if (context.mounted) sayDownloadsStayed(context, stayed);
}

/// Says why [stayed] downloads are still there after a delete: Windows
/// doesn't delete a video that another program has open.
void sayDownloadsStayed(BuildContext context, int stayed) {
  if (stayed == 0 || !context.mounted) return;
  say(context, AppLocalizations.of(context).downloadDeleteBusy(stayed));
}

/// "Friends · S1 E4", or a movie's title.
String downloadName(BuildContext context, Download d) => d.isEpisode
    ? context.joinMeta([
        context.titleOf(d.item),
        AppLocalizations.of(context).seasonEpisodeShort(d.season!, d.episode!),
      ])
    : context.titleOf(d.item);

/// "9 episodes · 2.2 GB".
String downloadsSummary(BuildContext context, List<Download> episodes) {
  final l10n = AppLocalizations.of(context);
  final bytes = episodes.fold<int>(0, (a, d) => a + (d.totalBytes ?? 0));
  return context.joinMeta([
    l10n.downloadEpisodeCount(episodes.length),
    if (bytes > 0) formatBytes(l10n, bytes),
  ]);
}
