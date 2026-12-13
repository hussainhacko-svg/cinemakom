import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/media_text.dart';
import '../../data/models/media_item.dart';
import '../../data/models/playback_models.dart';
import '../../data/repositories/library_repository.dart';
import '../../features/library/watched_flow.dart';
import 'tv_button.dart';
import 'tv_choice_panel.dart';

/// "Watched…" above the episodes (docs/WATCHED.md §3): the season, every
/// episode up to one, or one episode of those listed ([shown]). Afterwards a
/// panel says what changed and offers Undo.
class TvWatchedButton extends ConsumerWidget {
  const TvWatchedButton({
    super.key,
    required this.index,
    required this.series,
    required this.all,
    required this.season,
    required this.shown,
  });

  final int index;
  final MediaItem series;
  final List<Episode> all;
  final List<Episode> season;
  final List<Episode> shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TvButton(
    index: index,
    icon: Icons.check_circle_outline_rounded,
    label: AppLocalizations.of(context).watchedMenu,
    onSelect: () => _choose(context, ref),
  );

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    if (season.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final watched =
        ref.read(seriesProgressProvider(series.seriesId)).value ?? const {};
    final subtitle = context.joinMeta([
      context.titleOf(series),
      l10n.seasonNumber(season.first.season),
    ]);
    Future<Episode?> pick(String title) => showTvChoicePanel<Episode>(
      context,
      title: title,
      subtitle: subtitle,
      selected: shown.where((e) => !isWatched(watched, e)).firstOrNull,
      choices: [
        for (final e in shown)
          TvChoice(
            e,
            episodeLabel(l10n, e.numbering),
            caption: isWatched(watched, e) ? l10n.episodeWatched : null,
          ),
      ],
    );

    final action = await showTvChoicePanel<WatchedAction>(
      context,
      title: l10n.watchedMenu,
      subtitle: subtitle,
      choices: [
        for (final a in watchedActions(season, watched, one: true))
          TvChoice(a, watchedActionLabel(l10n, a)),
      ],
    );
    if (action == null || !context.mounted) return;
    var mark = true;
    final List<Episode> episodes;
    switch (action) {
      case WatchedAction.season:
        episodes = season;
      case WatchedAction.seasonUnwatched:
        episodes = season;
        mark = false;
      case WatchedAction.upTo:
        final last = await pick(l10n.markWatchedUpTo);
        if (last == null) return;
        episodes = episodesUpTo(all, last);
      case WatchedAction.one:
        final one = await pick(l10n.markOneEpisode);
        if (one == null) return;
        episodes = [one];
        mark = !isWatched(watched, one);
    }
    if (!context.mounted) return;
    final library = ref.read(libraryRepositoryProvider);
    final change = await setEpisodesWatched(
      ref,
      series,
      episodes,
      watched: mark,
    );
    if (!context.mounted) return;
    final count = change.before.length;
    await _offerUndo(
      context,
      library,
      change,
      mark
          ? l10n.episodesMarkedWatched(count)
          : l10n.episodesMarkedUnwatched(count),
    );
  }
}

/// Says what changed, with OK and Undo.
Future<void> _offerUndo(
  BuildContext context,
  LibraryRepository library,
  WatchedChange change,
  String message,
) async {
  final l10n = AppLocalizations.of(context);
  final undo = await showTvChoicePanel<bool>(
    context,
    title: l10n.watchedMenu,
    subtitle: message,
    choices: [
      TvChoice(false, l10n.tvOk),
      if (!change.isEmpty) TvChoice(true, l10n.undo),
    ],
  );
  if (undo ?? false) await library.restore(change);
}

/// A movie's Watched button on Details; OK switches it.
class TvMovieWatchedButton extends ConsumerWidget {
  const TvMovieWatchedButton({
    super.key,
    required this.index,
    required this.item,
  });

  final int index;
  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final watched =
        ref.watch(watchProgressProvider(item.id)).value?.isFinished ?? false;
    return TvButton(
      index: index,
      icon: watched
          ? Icons.check_circle_rounded
          : Icons.check_circle_outline_rounded,
      label: watched ? l10n.watched : l10n.markWatched,
      onSelect: () async {
        final library = ref.read(libraryRepositoryProvider);
        final change = await setMovieWatched(ref, item, watched: !watched);
        // OK again switches it back, but not to where it was left.
        final left = change.before[item.id]?.resumeAt != null;
        if (!left || !context.mounted) return;
        await _offerUndo(context, library, change, l10n.markedWatched);
      },
    );
  }
}
