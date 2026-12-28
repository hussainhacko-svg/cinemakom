import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/navigation.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/button_pair.dart';
import '../../app/widgets/context_menu.dart';
import '../../app/widgets/media_text.dart';
import '../../app/widgets/page_end.dart';
import '../../app/widgets/reading_width.dart';
import '../../app/widgets/sub_page.dart';
import '../../data/models/download.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/downloads_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../details/episode_view.dart';
import '../details/widgets/episode_list.dart';
import 'download_actions.dart';
import 'download_flow.dart';
import 'download_menu.dart';
import 'play_or_say.dart';
import 'widgets/download_tile.dart';

/// One series' downloaded episodes, a season at a time like on its own page
/// (DESIGN.md §8), each playing offline. It opens on the season watched last.
class SavedSeriesScreen extends ConsumerStatefulWidget {
  const SavedSeriesScreen({super.key, required this.titleId});

  final String titleId;

  @override
  ConsumerState<SavedSeriesScreen> createState() => _SavedSeriesScreenState();
}

class _SavedSeriesScreenState extends ConsumerState<SavedSeriesScreen> {
  int? _season;

  /// The picked block of a long season; `null` follows the episode watched
  /// last.
  int? _block;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final titleId = widget.titleId;
    final gutter = MarqueeSpace.pageGutter(MediaQuery.sizeOf(context).width);
    final all = ref.watch(downloadsProvider).value ?? const <Download>[];
    final episodes =
        all
            .where(
              (d) =>
                  d.titleId == titleId &&
                  d.isEpisode &&
                  d.status == DownloadStatus.complete,
            )
            .toList()
          ..sort(
            (a, b) => a.season != b.season
                ? (a.season ?? 0).compareTo(b.season ?? 0)
                : (a.episode ?? 0).compareTo(b.episode ?? 0),
          );
    final title = episodes.isEmpty
        ? l10n.navDownloads
        : context.titleOf(episodes.first.item);
    final watched =
        ref.watch(seriesProgressProvider(titleId)).value ?? const {};
    final byId = {for (final d in episodes) d.videoId: d};
    final view = EpisodeView(
      [for (final d in episodes) d.asEpisode!],
      watched,
      // Also when the episode watched last isn't downloaded itself.
      initialSeason: watched.values
          .fold<WatchProgress?>(
            null,
            (a, b) => a == null || b.updatedAt.isAfter(a.updatedAt) ? b : a,
          )
          ?.season,
      season: _season,
      block: _block,
    );
    final inSeason = [for (final e in view.inSeason) byId[e.id]!];
    final shown = view.shown;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ReadingWidth(
          gutter: gutter,
          centered: true,
          builder: (context, insets) => CustomScrollView(
            slivers: [
              SubPageHeader(title: title, gutter: insets.start),
              if (episodes.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: DownloadsEmpty(l10n.downloadsEmpty),
                )
              else ...[
                SliverPadding(
                  padding: insets,
                  sliver: SliverList.list(
                    children: [
                      if (view.seasons.length > 1) ...[
                        SeasonChips(
                          seasons: view.seasons,
                          selected: view.season,
                          onSelect: (s) => setState(() {
                            _season = s;
                            _block = null;
                          }),
                        ),
                        const SizedBox(height: MarqueeSpace.m),
                      ],
                      _SeasonCard(
                        episodes: inSeason,
                        // The only season: "Delete all" below is the same.
                        canDelete: view.seasons.length > 1,
                      ),
                      if (view.blocks > 1) ...[
                        const SizedBox(height: MarqueeSpace.xs),
                        BlockChips(
                          key: ValueKey(view.season),
                          count: view.blocks,
                          selected: view.block,
                          label: (b) {
                            final (first, last) = view.range(b);
                            return first == last
                                ? '$first'
                                : l10n.episodeRange(first, last);
                          },
                          onSelect: (b) => setState(() => _block = b),
                        ),
                        const SizedBox(height: MarqueeSpace.s),
                      ],
                    ],
                  ),
                ),
                SliverPadding(
                  padding: insets,
                  sliver: SliverToBoxAdapter(
                    child: Builder(
                      builder: (context) {
                        final numeralWidth = episodeNumeralWidth(
                          context,
                          shown,
                        );
                        return Column(
                          children: [
                            for (final e in shown)
                              _EpisodeFile(
                                key: ValueKey(e.id),
                                episode: e,
                                download: byId[e.id]!,
                                progress: watched[e.id],
                                numeralWidth: numeralWidth,
                                // Stay on this season: it follows the episode
                                // watched last, which Clear progress may be
                                // on.
                                onOpenMenu: () => setState(() {
                                  _season = view.season;
                                  _block = view.block;
                                }),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: insets.copyWith(
                      top: MarqueeSpace.m,
                      bottom: pageEndSpace(context),
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) => Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: ButtonPair(
                          width: math.min(box.maxWidth, ButtonPair.maxWidth),
                          hasIcons: true,
                          labels: [
                            l10n.downloadGoToSeries,
                            l10n.downloadDeleteAllShort,
                          ],
                          first: OutlinedButton.icon(
                            style: ButtonPair.style,
                            onPressed: () =>
                                openTitle(context, episodes.first.item),
                            icon: const Icon(
                              Icons.info_outline_rounded,
                              size: ButtonPair.iconSize,
                            ),
                            label: Text(l10n.downloadGoToSeries),
                          ),
                          second: OutlinedButton.icon(
                            style: ButtonPair.style,
                            onPressed: () async {
                              if (await confirmDeleteTitle(
                                    context,
                                    ref,
                                    titleId,
                                    title,
                                  ) &&
                                  context.mounted) {
                                context.pop();
                              }
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: ButtonPair.iconSize,
                            ),
                            label: Text(l10n.downloadDeleteAllShort),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The season on screen: its poster, how much it holds, and its delete.
class _SeasonCard extends ConsumerWidget {
  const _SeasonCard({required this.episodes, required this.canDelete});

  final List<Download> episodes;
  final bool canDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    void delete() => confirmDeleteSeason(context, ref, episodes);
    return DownloadTile(
      posterUrl: episodes.first.posterUrl,
      posterWidth: 64,
      menu: canDelete
          ? () => [ContextMenuItem(l10n.downloadDeleteSeason, delete)]
          : null,
      trailing: [
        if (canDelete)
          IconButton(
            tooltip: l10n.downloadDeleteSeason,
            onPressed: delete,
            icon: const Icon(Icons.delete_outline_rounded, size: 22),
          ),
      ],
      children: [
        Text(l10n.seasonNumber(episodes.first.season!), style: text.title),
        const SizedBox(height: 2),
        Text(downloadsSummary(context, episodes), style: text.caption),
      ],
    );
  }
}

class _EpisodeFile extends ConsumerWidget {
  const _EpisodeFile({
    super.key,
    required this.episode,
    required this.download,
    required this.progress,
    required this.numeralWidth,
    required this.onOpenMenu,
  });

  final Episode episode;
  final Download download;
  final WatchProgress? progress;
  final double numeralWidth;
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final d = download;
    final missing = ref.watch(isDownloadMissingProvider(d.videoId));
    void menu() {
      onOpenMenu();
      showDownloadMenu(context, ref, d, titleLink: false);
    }

    return EpisodeRow(
      episode: episode,
      numeralWidth: numeralWidth,
      progress: progress,
      file: [
        d.quality,
        if (d.totalBytes case final b? when b > 0) formatBytes(l10n, b),
      ],
      problem: missing ? l10n.downloadFileRemoved : null,
      onTap: missing ? menu : () => playOrSay(context, ref, d.request),
      onMenu: menu,
      menu: () {
        onOpenMenu();
        return downloadContextMenu(context, ref, d, titleLink: false);
      },
      trailing: IconButton(
        tooltip: l10n.playerMore,
        onPressed: menu,
        icon: const Icon(Icons.more_horiz_rounded),
      ),
    );
  }
}
