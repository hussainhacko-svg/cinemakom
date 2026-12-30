import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/navigation.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/bulb_loader.dart';
import '../../app/widgets/choice_picker.dart';
import '../../app/widgets/context_menu.dart';
import '../../app/widgets/error_view.dart';
import '../../app/widgets/media_row.dart';
import '../../app/widgets/media_text.dart';
import '../../app/widgets/page_end.dart';
import '../../app/widgets/sub_page.dart';
import '../../core/network/reachability_providers.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import '../downloads/play_or_say.dart';
import '../downloads/widgets/download_buttons.dart';
import '../library/new_episodes_providers.dart';
import '../library/widgets/watched_button.dart';
import 'details_providers.dart';
import 'title_menu.dart';
import 'widgets/credits_row.dart';
import 'widgets/details_header.dart';
import 'widgets/episode_list.dart';

/// A title's page, pushed inside the current tab (DESIGN.md §8): poster,
/// title and metadata, Play and Trailer, synopsis, genres, episodes for a
/// series, cast and crew, and "More like this".
///
/// [args] (what the list showed) lets the header draw at once; the full
/// record loads behind it.
class DetailsScreen extends ConsumerWidget {
  const DetailsScreen({super.key, required this.id, this.args});

  final String id;
  final TitleArgs? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // At most pageWidth wide, in the middle of a wide window.
    final gutter = MarqueeSpace.pageGutter(MediaQuery.sizeOf(context).width);
    final details = ref.watch(detailsProvider(id));
    final record = details.value;
    final item = record?.item ?? args?.item;

    Widget page(Widget body) => Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                gutter - 4,
                MarqueeSpace.m,
                gutter,
                0,
              ),
              child: const BackPill(),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );

    if (item == null) {
      if (details.hasError) {
        return page(
          AboveBottomBar(
            child: ErrorView(
              error: details.error!,
              onRetry: () => ref.invalidate(detailsProvider(id)),
            ),
          ),
        );
      }
      if (details.isLoading) {
        return page(
          AboveBottomBar(
            child: Center(child: BulbLoader(semanticLabel: l10n.loading)),
          ),
        );
      }
      return page(
        AboveBottomBar(
          child: Center(
            child: Text(
              l10n.titleUnavailable,
              style: MarqueeText.of(context).body,
            ),
          ),
        ),
      );
    }

    if (item.isSeries) ref.watch(seenEpisodesProvider(item.seriesId));
    List<ContextMenuItem> episodeItems(Episode episode) => episodeMenu(
      context,
      ref,
      series: item,
      episode: episode,
      onPlay: () => playOrSay(
        context,
        ref,
        PlaybackRequest(item: item, episode: episode),
      ),
    );
    // Said once: the episodes and More like this fail for the same reason.
    final unloaded = record == null && details.hasError;
    final gone = titleIsGone(
      details,
      item.isSeries ? ref.watch(seriesEpisodesProvider(item.seriesId)) : null,
    );
    return page(
      ListView(
        padding: EdgeInsetsDirectional.only(bottom: pageEndSpace(context)),
        children: [
          DetailsHeader(
            item: item,
            details: record,
            gutter: gutter,
            unloaded: unloaded,
          ),
          if (unloaded)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                gutter,
                MarqueeSpace.l,
                gutter,
                0,
              ),
              child: ErrorView(
                error: details.error!,
                onRetry: () => ref.invalidate(detailsProvider(id)),
                compact: true,
              ),
            ),
          if (gone)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                gutter,
                MarqueeSpace.l,
                gutter,
                0,
              ),
              child: Text(
                item.isSeries ? l10n.seriesGone : l10n.titleGone,
                style: MarqueeText.of(context).body
                    .copyWith(color: context.palette.creamSoft),
              ),
            ),
          if (item.isSeries)
            EpisodeList(
              // Keeps its season when the message above it goes.
              key: const ValueKey('episodes'),
              seriesId: item.seriesId,
              gutter: gutter,
              pageSays: unloaded || gone,
              onPlay: (episode) => playOrSay(
                context,
                ref,
                PlaybackRequest(item: item, episode: episode),
              ),
              menu: episodeItems,
              onMenu: (episode) => showMenuPicker(
                context,
                title: context.joinMeta([
                  context.titleOf(item),
                  episodeLabel(l10n, episode.numbering),
                ]),
                items: episodeItems(episode),
              ),
              initialSeason: args?.item.rootSeriesId != null
                  ? args?.item.season
                  : null,
              trailing: (episode) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EpisodeWatchedButton(series: item, episode: episode),
                  EpisodeDownloadButton(series: item, episode: episode),
                ],
              ),
              seasonAction: (season, shown) => Wrap(
                spacing: MarqueeSpace.m,
                runSpacing: MarqueeSpace.s,
                children: [
                  SeasonDownloadButton(series: item, season: season),
                  SeasonWatchedButton(
                    series: item,
                    season: season,
                    shown: shown,
                  ),
                ],
              ),
              centered: true,
            ),
          if (record != null) CreditsRow(details: record, gutter: gutter),
          if (!unloaded) _MoreLikeThis(id: id, gutter: gutter),
        ],
      ),
    );
  }
}

class _MoreLikeThis extends ConsumerWidget {
  const _MoreLikeThis({required this.id, required this.gutter});

  final String id;
  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = ref.watch(recommendationsProvider(id));
    // Nothing to say in a row that can't load: it comes when Cinemana does
    // (docs/OFFLINE.md §4.7).
    final away = ref.watch(reachProvider.select((r) => r.isAway));
    if (away && !recs.hasValue) return const SizedBox.shrink();
    return MediaRow(
      gutter: gutter,
      title: AppLocalizations.of(context).moreLikeThis,
      items: recs.value ?? const [],
      loading: recs.isLoading,
      error: recs.hasError ? recs.error : null,
      onRetry: () => ref.invalidate(recommendationsProvider(id)),
    );
  }
}
