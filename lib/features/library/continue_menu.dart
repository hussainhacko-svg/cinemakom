import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/navigation.dart';
import '../../app/widgets/choice_picker.dart';
import '../../app/widgets/context_menu.dart';
import '../../app/widgets/error_view.dart';
import '../../app/widgets/media_text.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/reachability_providers.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/media_repository.dart';
import '../downloads/download_actions.dart';
import '../downloads/download_flow.dart';
import 'clear_progress.dart' show sayWithUndo;
import 'library_providers.dart';

/// Plays [entry]: the next episode when it offers one, otherwise the movie
/// or episode where it was left (the player resumes by itself).
///
/// What isn't downloaded can't play while Cinemana can't be reached: it says
/// so, and looks whether it's back (docs/OFFLINE.md §4.5).
void playContinue(BuildContext context, WidgetRef ref, ContinueEntry entry) {
  final reach = ref.read(reachProvider).state;
  if (reach.isAway && !ref.read(isDownloadedProvider(entry.videoId))) {
    unawaited(ref.read(reachabilityProvider).checkNow());
    final message = errorMessage(
      AppLocalizations.of(context),
      const ApiException(ApiErrorKind.unreachable),
      reach: reach,
      health: ref.read(cinemanaHealthProvider).value,
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  openPlayer(context, continueRequest(entry));
}

/// What can be done with a Continue card (DESIGN.md §5): play it, open its
/// title's page ([openLabel]), mark it as watched, download it (or what its
/// download is doing) and take it off the list. Up next has nothing to mark:
/// that episode hasn't been started. Clear progress isn't here: it looked the
/// same as Remove. It's on the title's page. [context] and [ref] are the
/// card's.
List<ContextMenuItem> continueMenu(
  BuildContext context,
  WidgetRef ref,
  ContinueEntry entry, {
  required String openLabel,
}) {
  final l10n = AppLocalizations.of(context);
  final p = entry.progress;
  final videoId = entry.videoId;
  return [
    ContextMenuItem(l10n.play, () {
      if (context.mounted) playContinue(context, ref, entry);
    }),
    ContextMenuItem(openLabel, () {
      if (context.mounted) openTitle(context, p.item);
    }),
    if (entry.upNext == null)
      ContextMenuItem(l10n.markWatched, () {
        if (context.mounted) _markWatched(context, ref, p);
      }),
    ContextMenuItem(
      downloadStateLabel(
        context,
        ref.read(downloadOfProvider(videoId)),
        ref.read(progressOfProvider(videoId)),
        missing: ref.read(isDownloadMissingProvider(videoId)),
      ),
      () {
        if (context.mounted) _download(context, ref, entry, videoId);
      },
    ),
    ContextMenuItem(l10n.removeFromContinue, () {
      if (context.mounted) _remove(context, ref, p);
    }),
  ];
}

/// [continueMenu] in a picker: a long press, or the card's "⋯".
Future<void> showContinueMenu(
  BuildContext context,
  WidgetRef ref,
  ContinueEntry entry,
) async {
  final l10n = AppLocalizations.of(context);
  final item = entry.progress.item;
  await showMenuPicker(
    context,
    title: context.titleOf(item),
    items: continueMenu(
      context,
      ref,
      entry,
      openLabel: item.isSeries
          ? l10n.downloadGoToSeries
          : l10n.downloadGoToMovie,
    ),
  );
}

/// Takes the title off Continue watching until it is watched again, with
/// Undo.
Future<void> _remove(
  BuildContext context,
  WidgetRef ref,
  WatchProgress p,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(libraryRepositoryProvider);
  await library.hideFromContinue(p.titleId);
  sayWithUndo(
    messenger,
    l10n,
    l10n.removedFromContinue,
    () => library.showInContinue(p.titleId),
  );
}

/// Marks [p] as watched to the end, with Undo: a movie leaves the list, a
/// series goes on to its next episode.
Future<void> _markWatched(
  BuildContext context,
  WidgetRef ref,
  WatchProgress p,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(libraryRepositoryProvider);
  await library.save(p.asWatched());
  sayWithUndo(messenger, l10n, l10n.markedWatched, () => library.save(p));
}

/// Downloads the movie or episode the card plays; a started one opens its
/// own menu.
Future<void> _download(
  BuildContext context,
  WidgetRef ref,
  ContinueEntry entry,
  String videoId,
) async {
  final started = ref.read(downloadOfProvider(videoId));
  if (started != null) return showDownloadMenu(context, ref, started);
  final p = entry.progress;
  final series = p.seriesId;
  if (series == null) return startDownload(context, ref, p.item);
  var episode = entry.upNext;
  if (episode == null) {
    // The history knows the episode's number, the download needs all of it.
    final l10n = AppLocalizations.of(context);
    String? problem;
    try {
      final episodes = await ref.read(mediaRepositoryProvider).episodes(series);
      episode = episodes.where((e) => e.id == videoId).firstOrNull;
      if (episode == null) problem = l10n.downloadProblemUnavailable;
    } on Object catch (e) {
      problem = errorMessage(l10n, e);
    }
    if (!context.mounted) return;
    if (problem != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
  }
  await startDownload(context, ref, p.item, episode: episode);
}
