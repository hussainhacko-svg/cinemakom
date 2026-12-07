import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/widgets/choice_picker.dart';
import '../../../app/widgets/media_text.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/playback_models.dart';
import '../../../data/repositories/library_repository.dart';
import '../../details/details_providers.dart';
import '../watched_flow.dart';

/// Marks [episodes] and says so, with Undo.
Future<void> markEpisodes(
  BuildContext context,
  WidgetRef ref,
  MediaItem series,
  List<Episode> episodes, {
  required bool watched,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(libraryRepositoryProvider);
  final change = await setEpisodesWatched(
    ref,
    series,
    episodes,
    watched: watched,
  );
  _offerUndo(
    messenger,
    l10n,
    library,
    change,
    watched
        ? l10n.episodesMarkedWatched(change.before.length)
        : l10n.episodesMarkedUnwatched(change.before.length),
  );
}

/// Marks the movie [item] and says so, with Undo.
Future<void> markMovie(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  required bool watched,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(libraryRepositoryProvider);
  final change = await setMovieWatched(ref, item, watched: watched);
  _offerUndo(
    messenger,
    l10n,
    library,
    change,
    watched ? l10n.markedWatched : l10n.markedUnwatched,
  );
}

void _offerUndo(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  LibraryRepository library,
  WatchedChange change,
  String message,
) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        persist: false,
        action: change.isEmpty
            ? null
            : SnackBarAction(
                label: l10n.undo,
                onPressed: () => library.restore(change),
              ),
      ),
    );
}

/// Details' Watched button for a movie: a secondary pill, "Mark as watched",
/// or "Watched" with the check filled.
class WatchedPill extends ConsumerWidget {
  const WatchedPill({super.key, required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final watched =
        ref.watch(watchProgressProvider(item.id)).value?.isFinished ?? false;
    return Semantics(
      toggled: watched,
      child: OutlinedButton.icon(
        onPressed: () => markMovie(context, ref, item, watched: !watched),
        icon: Icon(
          watched
              ? Icons.check_circle_rounded
              : Icons.check_circle_outline_rounded,
          size: 18,
          color: watched ? context.palette.bulb : null,
        ),
        label: Text(watched ? l10n.watched : l10n.markWatched),
      ),
    );
  }
}

/// An episode row's check: filled once watched; a tap switches it.
class EpisodeWatchedButton extends ConsumerWidget {
  const EpisodeWatchedButton({
    super.key,
    required this.series,
    required this.episode,
  });

  final MediaItem series;
  final Episode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final watched = ref.watch(
      seriesProgressProvider(series.seriesId)
          .select((p) => isWatched(p.value ?? const {}, episode)),
    );
    return IconButton(
      tooltip: watched ? l10n.markUnwatched : l10n.markWatched,
      isSelected: watched,
      onPressed: () =>
          markEpisodes(context, ref, series, [episode], watched: !watched),
      style: IconButton.styleFrom(fixedSize: const Size.square(40)),
      icon: Icon(
        Icons.check_circle_outline_rounded,
        size: 20,
        color: context.palette.dust,
      ),
      selectedIcon: Icon(
        Icons.check_circle_rounded,
        size: 20,
        color: context.palette.bulb,
      ),
    );
  }
}

/// "Watched…" beside Download season: the season, or everything up to one
/// of the episodes on screen ([shown]).
class SeasonWatchedButton extends ConsumerWidget {
  const SeasonWatchedButton({
    super.key,
    required this.series,
    required this.season,
    required this.shown,
  });

  final MediaItem series;
  final List<Episode> season;
  final List<Episode> shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OutlinedButton.icon(
    onPressed: () => _choose(context, ref),
    icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
    label: Text(AppLocalizations.of(context).watchedMenu),
  );

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    if (season.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final number = season.first.season;
    final watched =
        ref.read(seriesProgressProvider(series.seriesId)).value ?? const {};
    final action = await showChoicePicker<WatchedAction?>(
      context,
      title: l10n.seasonNumber(number),
      selected: null,
      choices: [
        for (final a in watchedActions(season, watched))
          Choice(a, watchedActionLabel(l10n, a)),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case WatchedAction.season:
        await markEpisodes(context, ref, series, season, watched: true);
      case WatchedAction.seasonUnwatched:
        await markEpisodes(context, ref, series, season, watched: false);
      case WatchedAction.upTo || WatchedAction.one:
        final last = await showChoicePicker<Episode?>(
          context,
          title: l10n.markWatchedUpTo,
          selected: null,
          choices: [
            for (final e in shown) Choice(e, episodeLabel(l10n, e.numbering)),
          ],
        );
        if (last == null || !context.mounted) return;
        await markUpTo(context, ref, series, last);
    }
  }
}

/// Marks every episode up to [last], earlier seasons included.
Future<void> markUpTo(
  BuildContext context,
  WidgetRef ref,
  MediaItem series,
  Episode last,
) => markEpisodes(
  context,
  ref,
  series,
  episodesUpTo(
    ref.read(episodesProvider(series.seriesId)).value ?? const [],
    last,
  ),
  watched: true,
);
