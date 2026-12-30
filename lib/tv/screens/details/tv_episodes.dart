import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/media_text.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/playback_models.dart';
import '../../../data/models/playback_request.dart';
import '../../../data/models/watch_progress.dart';
import '../../../features/details/episode_view.dart';
import '../../focus/tv_focusable.dart';
import '../../focus/tv_scopes.dart';
import '../../focus/tv_zone.dart';
import '../../theme/tv_space.dart';
import '../../theme/tv_text.dart';
import '../../widgets/tv_button.dart';
import '../../widgets/tv_clear_progress.dart';
import '../../widgets/tv_downloads.dart';
import '../../widgets/tv_focus_look.dart';
import '../../widgets/tv_play_or_say.dart';
import '../../widgets/tv_row.dart';
import '../../widgets/tv_watched.dart';

/// Room beside each pane's list for a focus ring, which the list clips.
const double _ringRoom = 8;

/// The rows' heights, fixed so each list can open on a row far down
/// ([_PaneList]).
const double _seasonHeight = 48;
const double _episodeHeight = 60;

/// One entry of the seasons column: a season, or one block of 50 of a long
/// season ("1–50"; [block] set).
typedef _Entry = ({int season, int? block});

/// Details' episodes on TV (docs/TV.md §7.3–7.4, the two-pane design): the
/// seasons column beside the episodes, a split (zone [order]).
/// - Moving onto a season shows its episodes, no OK needed. A long season
///   (over 50 episodes) lists its blocks under it; a one-season show like
///   One Piece lists only the blocks.
/// - Right enters the episodes where they were left (else the one playing or
///   watched last); Left from an episode goes back to the selected season.
/// - Each episode row is a row of cells, the episode (OK plays it) and its
///   download button, so Up and Down keep the cell: a whole season can be
///   downloaded one by one going down the button column. One that was
///   watched, even partly, has Clear progress between the two.
/// - Above the episodes, "Download season 3" downloads the season picked:
///   one Up from the first episode. (In the actions row it could only be
///   reached by going up through the seasons, which picked Season 1.)
/// Both columns scroll by themselves under one heading.
///
/// The player's Episodes panel uses the same panes ([downloads] off,
/// [onPlay] switching in place, [currentId] marked "Playing").
class TvEpisodes extends ConsumerWidget {
  const TvEpisodes({
    super.key,
    required this.order,
    required this.series,
    required this.all,
    required this.view,
    required this.watched,
    required this.onSelect,
    this.onPlay,
    this.onClear,
    this.currentId,
    this.downloads = true,
    this.marks = false,
    this.wholeSeason = true,
    this.initial = false,
    this.heading = true,
    this.height = defaultHeight,
    this.edge = TvSpace.safeH,
    this.seasonsWidth = 210,
  });

  final int order;
  final MediaItem series;
  final List<Episode> all;
  final EpisodeView view;
  final Map<String, WatchProgress> watched;
  final void Function(int season, int? block) onSelect;

  /// OK on an episode; by default it opens the player.
  final ValueChanged<Episode>? onPlay;

  /// Clear progress on an episode that was watched; `null`: not offered (the
  /// player's panel). Needs [downloads], whose rows have the cells.
  final void Function(Episode episode, WatchProgress progress)? onClear;

  /// The episode playing now, marked in the list.
  final String? currentId;

  /// Download season and each episode's download button.
  final bool downloads;

  /// "Watched…" above the episodes, beside Download season (Details).
  final bool marks;

  /// Download season is there. Not over the downloaded episodes alone
  /// (docs/OFFLINE.md §4.7).
  final bool wholeSeason;

  /// Focus starts on the episodes (at the anchor): the player's panel.
  final bool initial;

  /// The EPISODES heading above the panes.
  final bool heading;

  /// The panes' height; infinite fills the space given (a panel).
  final double height;

  /// The space outside the panes: the page's safe area on Details, nothing
  /// in a panel (it has its own padding).
  final double edge;
  final double seasonsWidth;

  static const double defaultHeight = 360;

  List<_Entry> _entries() {
    final entries = <_Entry>[];
    for (final s in view.seasons) {
      final count = all.where((e) => e.season == s).length;
      final blocks = (count / episodeBlockSize).ceil();
      if (blocks <= 1 || view.seasons.length > 1) {
        entries.add((season: s, block: null));
      }
      if (blocks > 1) {
        for (var b = 0; b < blocks; b++) {
          entries.add((season: s, block: b));
        }
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entries = _entries();
    // Row 0 is Download season and/or Watched…; episode i is row i + above,
    // its play cell, Clear progress (when watched), then its download button.
    final showDownloadSeason = downloads && wholeSeason;
    final showMarks = marks && wholeSeason;
    final above = showDownloadSeason || showMarks ? 1 : 0;
    final columns = downloads || onClear != null ? 3 : 1;
    var selected = entries.indexWhere(
      (e) => e.season == view.season && e.block == view.block,
    );
    if (selected < 0) {
      selected = entries.indexWhere((e) => e.season == view.season);
    }
    final shown = view.shown;
    final anchorAt = view.anchor == null ? -1 : shown.indexOf(view.anchor!);
    final digits = shown.fold<int>(
      2,
      (w, e) =>
          '${e.numbering.first}'.length > w ? '${e.numbering.first}'.length : w,
    );

    String entryLabel(_Entry e) {
      final block = e.block;
      if (block == null) return l10n.seasonNumber(e.season);
      final (first, last) = EpisodeView(
        all,
        watched,
        season: e.season,
      ).range(block);
      return first == last ? '$first' : l10n.episodeRange(first, last);
    }

    // The lists' outer padding: the page's safe area, or (in a panel, with
    // no edge) room for the ring, which the lists clip.
    final outer = edge > 0 ? edge : _ringRoom;
    final panes = TvGroup.split(
      order: order,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: edge + seasonsWidth + _ringRoom,
            child: TvZone.column(
              // The downloaded episodes' seasons aren't the whole list's: it
              // starts again on the one shown.
              key: ValueKey(wholeSeason),
              order: 0,
              initialIndex: selected < 0 ? 0 : selected,
              pageWhole: true,
              keyline: 0,
              child: _PaneList(
                start: selected < 0 ? 0 : selected,
                extent: (_) => _seasonHeight,
                gap: 6,
                padding: EdgeInsetsDirectional.only(
                  start: outer,
                  end: _ringRoom,
                ),
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final e = entries[i];
                  return _SeasonEntry(
                    index: i,
                    label: entryLabel(e),
                    block: e.block != null,
                    selected: i == selected,
                    onFocus: () => onSelect(e.season, e.block),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 32 - 2 * _ringRoom),
          Expanded(
            child: TvZone.grid(
              // A new season or block starts on its anchor episode.
              key: ValueKey((view.season, view.block, wholeSeason)),
              order: 1,
              columns: columns,
              initial: initial,
              // With header/cells, row 0 is Download season / Watched… and
              // episode i is row i + above: play cell, Clear progress, download.
              initialIndex: ((anchorAt < 0 ? 0 : anchorAt) + above) * columns,
              pageWhole: true,
              keyline: 0,
              child: _PaneList(
                start: anchorAt < 0 ? 0 : anchorAt + above,
                extent: (row) =>
                    row < above ? TvSpace.minTarget : _episodeHeight,
                gap: 8,
                padding: EdgeInsetsDirectional.only(
                  start: _ringRoom,
                  end: outer,
                ),
                itemCount: shown.length + above,
                itemBuilder: (context, row) {
                  void play(Episode e) => onPlay != null
                      ? onPlay!(e)
                      : tvPlayOrSay(
                          context,
                          ref,
                          PlaybackRequest(item: series, episode: e),
                        );
                  if (row < above) {
                    return Wrap(
                      spacing: 14,
                      children: [
                        if (showDownloadSeason)
                          _SeasonDownload(
                            series: series,
                            season: view.season,
                            episodes: view.inSeason,
                          ),
                        if (showMarks)
                          TvWatchedButton(
                            index: showDownloadSeason ? 1 : 0,
                            series: series,
                            all: all,
                            season: view.inSeason,
                            shown: shown,
                          ),
                      ],
                    );
                  }
                  final i = row - above;
                  final progress = watched[shown[i].id];
                  if (columns == 1) {
                    return _EpisodeCell(
                      index: row,
                      episode: shown[i],
                      progress: progress,
                      numeralWidth: 18.0 * digits + 16,
                      playing: shown[i].id == currentId,
                      onSelect: () => play(shown[i]),
                    );
                  }
                  return Row(
                    children: [
                      Expanded(
                        child: _EpisodeCell(
                          index: row * columns,
                          episode: shown[i],
                          progress: progress,
                          numeralWidth: 18.0 * digits + 16,
                          playing: shown[i].id == currentId,
                          onSelect: () => play(shown[i]),
                        ),
                      ),
                      if (onClear != null && progress != null) ...[
                        const SizedBox(width: 16),
                        TvEpisodeClearButton(
                          index: row * columns + 1,
                          what: episodeLabel(l10n, shown[i].numbering),
                          onSelect: () => onClear!(shown[i], progress),
                        ),
                      ],
                      if (downloads) ...[
                        const SizedBox(width: 16),
                        TvEpisodeDownloadButton(
                          index: row * columns + 2,
                          series: series,
                          episode: shown[i],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading) ...[
          TvSectionTitle(l10n.episodesHeading),
          const SizedBox(height: 4),
        ],
        if (height.isFinite)
          SizedBox(height: height, child: panes)
        else
          Expanded(child: panes),
      ],
    );
  }
}

/// One pane's rows, opened with row [start] in the middle. The list builds
/// only the rows near the ones on screen, and a zone can focus only a row
/// that's built: opened at the top, the focus stopped at episode 9 with
/// episode 21 playing.
class _PaneList extends StatefulWidget {
  const _PaneList({
    required this.start,
    required this.extent,
    required this.gap,
    required this.padding,
    required this.itemCount,
    required this.itemBuilder,
  });

  /// The row the zone's focus enters on.
  final int start;

  /// Each row's height.
  final double Function(int row) extent;
  final double gap;

  /// At the sides; above and below there's room for the focus ring, which
  /// the list clips.
  final EdgeInsetsDirectional padding;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_PaneList> createState() => _PaneListState();
}

class _PaneListState extends State<_PaneList> {
  ScrollController? _controller;

  /// Where the list is scrolled to with row [_PaneList.start] in the middle
  /// of [height].
  double _offset(double height) {
    var top = _ringRoom;
    var all = 2 * _ringRoom - widget.gap;
    for (var i = 0; i < widget.itemCount; i++) {
      final row = widget.extent(i) + widget.gap;
      if (i < widget.start) top += row;
      all += row;
    }
    final middle = top - (height - widget.extent(widget.start)) / 2;
    return middle.clamp(0.0, math.max(0.0, all - height));
  }

  @override
  void didUpdateWidget(_PaneList old) {
    super.didUpdateWidget(old);
    // What was watched can load after the episodes. Once the focus was here,
    // the list stays where it was left.
    if (old.start == widget.start) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || TvZoneScope.maybeOf(context)?.remembered != null) return;
      final position = _controller?.position;
      position?.jumpTo(_offset(position.viewportDimension));
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListView.separated(
      controller: _controller ??= ScrollController(
        initialScrollOffset: _offset(box.maxHeight),
        keepScrollOffset: false,
      ),
      padding: widget.padding.copyWith(top: _ringRoom, bottom: _ringRoom),
      // Quick presses on Apple TV's remote don't outrun the rows built.
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      itemCount: widget.itemCount,
      separatorBuilder: (_, _) => SizedBox(height: widget.gap),
      itemBuilder: widget.itemBuilder,
    ),
  );
}

class _SeasonEntry extends StatelessWidget {
  const _SeasonEntry({
    required this.index,
    required this.label,
    required this.block,
    required this.selected,
    required this.onFocus,
  });

  final int index;
  final String label;
  final bool block;
  final bool selected;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeTvText.of(context);
    return TvFocusable(
      index: index,
      label: label,
      onFocus: onFocus,
      onSelect: onFocus,
      builder: (context, focused) => TvRing(
        on: focused,
        radius: 12,
        child: Container(
          height: _seasonHeight,
          alignment: AlignmentDirectional.centerStart,
          padding: EdgeInsetsDirectional.only(start: block ? 32 : 16, end: 16),
          decoration: BoxDecoration(
            color: selected || focused ? context.palette.boothRaised : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.body
                .withWeight(FontWeight.w500)
                .copyWith(
                  height: 1.2,
                  color: selected ? context.palette.bulb : context.palette.dust,
                ),
          ),
        ),
      ),
    );
  }
}

/// An episode's play cell (the TV episodes design): the numeral (`bulb`
/// when started, `cream` when watched, `dustDim` when new), "Episode 6",
/// its length and how much is left, with a bar while it's under way.
class _EpisodeCell extends StatelessWidget {
  const _EpisodeCell({
    required this.index,
    required this.episode,
    required this.numeralWidth,
    required this.onSelect,
    this.progress,
    this.playing = false,
  });

  final int index;
  final Episode episode;
  final WatchProgress? progress;
  final double numeralWidth;
  final VoidCallback onSelect;

  /// The episode the player is on: a `boothRaised` row and "Playing" in
  /// `bulb` (DESIGN.md §5: the current episode sits on `boothRaised`).
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final progress = this.progress;
    final finished = progress?.isFinished ?? false;
    final started = progress != null && !finished;
    final label = episodeLabel(l10n, episode.numbering);
    final meta = context.joinMeta([
      if (episode.duration case final d?) formatDuration(l10n, d),
      if (playing)
        l10n.tvPlaying
      else if (started)
        minutesLeft(l10n, progress.remaining)
      else if (finished)
        l10n.episodeWatched,
    ]);
    return TvFocusable(
      index: index,
      label: meta.isEmpty ? label : '$label, $meta',
      onSelect: onSelect,
      builder: (context, focused) => TvRing(
        on: focused,
        radius: 12,
        child: Container(
          height: _episodeHeight,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: focused || playing ? context.palette.boothRaised : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              SizedBox(
                width: numeralWidth,
                child: Text(
                  '${episode.numbering.first}'.padLeft(2, '0'),
                  maxLines: 1,
                  softWrap: false,
                  style: text.numeral.copyWith(
                    fontSize: 32,
                    color: started
                        ? context.palette.bulb
                        : finished
                        ? context.palette.cream
                        : context.palette.dustDim,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.body
                                .withWeight(FontWeight.w600)
                                .copyWith(
                                  height: 1.2,
                                  color: context.palette.cream,
                                ),
                          ),
                        ),
                        if (episode.numbering.isFinale) ...[
                          const SizedBox(width: 8),
                          Text(
                            l10n.finalEpisode,
                            style: text.caption.copyWith(
                              color: context.palette.bulb,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        style: playing
                            ? text.caption.copyWith(color: context.palette.bulb)
                            : text.caption,
                      ),
                    if (started) ...[
                      const SizedBox(height: 4),
                      SizedBox(
                        width: 240,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress.fraction,
                            minHeight: 4,
                            color: context.palette.bulb,
                            backgroundColor: context.palette.velvet,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Download season 3": every episode of the season shown, in one quality.
class _SeasonDownload extends ConsumerWidget {
  const _SeasonDownload({
    required this.series,
    required this.season,
    required this.episodes,
  });

  final MediaItem series;
  final int season;
  final List<Episode> episodes;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TvButton(
    index: 0,
    icon: Icons.download_rounded,
    label: AppLocalizations.of(context).tvDownloadSeasonNumber(season),
    onSelect: () => tvStartSeasonDownload(context, ref, series, episodes),
  );
}
