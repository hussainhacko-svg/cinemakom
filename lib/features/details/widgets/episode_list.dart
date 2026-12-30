import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/bulb_loader.dart';
import '../../../app/widgets/controls.dart';
import '../../../app/widgets/error_view.dart';
import '../../../app/widgets/media_text.dart';
import '../../../app/widgets/row_scroller.dart';
import '../../../app/widgets/section_header.dart';
import '../../../data/models/playback_models.dart';
import '../../library/watched_flow.dart';
import '../details_providers.dart';
import '../episode_view.dart';

export '../episode_view.dart' show episodeBlockSize;
import '../../../app/widgets/progress_line.dart';
import '../../../app/widgets/context_menu.dart';
import '../../../app/widgets/pressable.dart';
import '../../../app/widgets/reading_width.dart';
import '../../../data/models/watch_progress.dart';
import '../../../data/repositories/library_repository.dart';

/// A series' seasons and episodes (DESIGN.md §5): season chips, range chips
/// for a long season, then one row per episode labelled from its numbering
/// ("Episode 7", "Episodes 7 & 8", a Final badge), never from its title.
///
/// It opens on the season and block of [currentId], else of the episode
/// watched last.
class EpisodeList extends ConsumerStatefulWidget {
  const EpisodeList({
    super.key,
    required this.seriesId,
    required this.gutter,
    required this.onPlay,
    this.initialSeason,
    this.currentId,
    this.trailing,
    this.seasonAction,
    this.menu,
    this.onMenu,
    this.centered = false,
    this.pageSays = false,
  });

  /// The page already says why nothing loads: without any episode to show,
  /// this leaves itself out (docs/OFFLINE.md O3).
  final bool pageSays;

  final String seriesId;
  final double gutter;

  /// At most `readingWidth` in the middle of a wide window instead of at
  /// the start (Details, DESIGN.md §8).
  final bool centered;

  /// Plays an episode (opens the player).
  final ValueChanged<Episode> onPlay;

  /// The season to open on (the one of the episode the list showed).
  final int? initialSeason;

  /// The episode playing now, marked in `bulb` (the player's panel). The
  /// list opens scrolled to it.
  final String? currentId;

  /// Shown at the end of each row (Details: the download button).
  final Widget Function(Episode episode)? trailing;

  /// A row's right-click menu on desktop (Details: Play and Download,
  /// docs/DESKTOP.md §5.7).
  final List<ContextMenuItem> Function(Episode episode)? menu;

  /// A row's long press (Details: the same choices in a picker).
  final void Function(Episode episode)? onMenu;

  /// Shown above the rows, for the season on screen and the block of it
  /// that is listed (Details: Download season and Watched…).
  final Widget Function(List<Episode> season, List<Episode> shown)?
  seasonAction;

  @override
  ConsumerState<EpisodeList> createState() => _EpisodeListState();
}

class _EpisodeListState extends ConsumerState<EpisodeList> {
  int? _season;

  /// The picked block of the season; `null` follows the anchor episode.
  int? _block;

  EpisodeView? _view;

  /// The season shown while only the downloaded episodes were listed: it
  /// stays when the rest comes.
  int? _savedSeason;

  final _current = GlobalKey();
  bool _revealed = false;

  /// Scrolls to the episode playing, the first time it's listed. One already
  /// in view stays put, with the seasons above it.
  void _revealCurrent() {
    if (_revealed) return;
    _revealed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _current.currentContext;
      if (!mounted || row == null) return;
      final box = row.findRenderObject()!;
      final position = Scrollable.maybeOf(row)?.position;
      if (position == null) return;
      final end = RenderAbstractViewport.of(box).getOffsetToReveal(box, 1);
      if (end.offset > position.pixels) {
        position.ensureVisible(box, alignment: 0.5);
      }
    });
  }

  /// Keeps the season and block on screen once an episode's menu is open:
  /// they follow the episode watched last, and Clear progress may be on it.
  void _stay(EpisodeView view) => setState(() {
    _season = view.season;
    _block = view.block;
  });

  @override
  Widget build(BuildContext context) {
    // A mark doesn't move the list to another season or block.
    ref.listen(episodeMarksProvider, (_, _) {
      _season = _view?.season ?? _season;
      _block = _view?.block ?? _block;
    });
    final l10n = AppLocalizations.of(context);
    final gutter = widget.gutter;
    final episodes = ref.watch(seriesEpisodesProvider(widget.seriesId));
    final all = episodes.list;
    final watched =
        ref.watch(seriesProgressProvider(widget.seriesId)).value ?? const {};

    final problem = widget.pageSays ? null : episodes.error;
    if (all.isEmpty && !episodes.loading && problem == null) {
      return const SizedBox.shrink();
    }
    Widget why(Object error) => ErrorView(
      error: error,
      onRetry: () => ref.invalidate(episodesProvider(widget.seriesId)),
      compact: true,
    );

    final Widget body;
    if (all.isEmpty) {
      body = problem != null && !episodes.loading
          ? why(problem)
          : episodes.loading
          ? Padding(
              padding: const EdgeInsets.all(MarqueeSpace.xxl),
              child: Center(child: BulbLoader(semanticLabel: l10n.loading)),
            )
          : const SizedBox.shrink();
    } else {
      final view = EpisodeView(
        all,
        watched,
        currentId: widget.currentId,
        initialSeason: widget.initialSeason,
        season: _season ?? (episodes.savedOnly ? null : _savedSeason),
        block: _block,
      );
      _view = view;
      if (episodes.savedOnly) _savedSeason = view.season;
      final seasons = view.seasons;
      final season = view.season;
      final blocks = view.blocks;
      final block = view.block;
      final shown = view.shown;
      final numeralWidth = episodeNumeralWidth(context, shown);
      if (shown.any((e) => e.id == widget.currentId)) _revealCurrent();
      String range(int b) {
        final (first, last) = view.range(b);
        return first == last ? '$first' : l10n.episodeRange(first, last);
      }

      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (problem != null) ...[
            why(problem),
            const SizedBox(height: MarqueeSpace.m),
          ],
          if (seasons.length > 1)
            SeasonChips(
              seasons: seasons,
              selected: season,
              onSelect: (s) => setState(() {
                _season = s;
                _block = null;
              }),
            ),
          if (blocks > 1) ...[
            if (seasons.length > 1) const SizedBox(height: MarqueeSpace.s),
            BlockChips(
              key: ValueKey(season),
              count: blocks,
              selected: block,
              label: range,
              onSelect: (b) => setState(() => _block = b),
            ),
          ],
          // Not over the downloaded ones alone: the season has others.
          if (widget.seasonAction case final action?
              when !episodes.savedOnly) ...[
            const SizedBox(height: MarqueeSpace.m),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: action(view.inSeason, shown),
            ),
          ],
          const SizedBox(height: MarqueeSpace.m),
          for (final e in shown)
            EpisodeRow(
              key: e.id == widget.currentId ? _current : null,
              episode: e,
              progress: watched[e.id],
              current: e.id == widget.currentId,
              numeralWidth: numeralWidth,
              onTap: () => widget.onPlay(e),
              menu: switch (widget.menu) {
                final menu? => () {
                  _stay(view);
                  return menu(e);
                },
                null => null,
              },
              onMenu: switch (widget.onMenu) {
                final onMenu? => () {
                  _stay(view);
                  onMenu(e);
                },
                null => null,
              },
              trailing: widget.trailing?.call(e),
            ),
        ],
      );
    }
    // At most readingWidth wide on a wide window (docs/DESKTOP.md §5.5).
    return ReadingWidth(
      gutter: gutter,
      centered: widget.centered,
      builder: (context, insets) => Padding(
        padding: insets.copyWith(top: MarqueeSpace.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(title: l10n.episodesHeading),
            const SizedBox(height: MarqueeSpace.s),
            body,
          ],
        ),
      ),
    );
  }
}

/// A series' seasons to pick from, here and on its downloads' page.
class SeasonChips extends StatelessWidget {
  const SeasonChips({
    super.key,
    required this.seasons,
    required this.selected,
    required this.onSelect,
  });

  final List<int> seasons;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BlockChips(
      count: seasons.length,
      selected: seasons.indexOf(selected),
      label: (i) => l10n.seasonNumber(seasons[i]),
      onSelect: (i) => onSelect(seasons[i]),
    );
  }
}

/// The range chips of a long season (and [SeasonChips]), built at once (a few
/// dozen at most) so the picked one can be scrolled into view: it can be far
/// along (episode 1,100 of One Piece).
class BlockChips extends StatefulWidget {
  const BlockChips({
    super.key,
    required this.count,
    required this.selected,
    required this.label,
    required this.onSelect,
  });

  final int count;
  final int selected;
  final String Function(int block) label;
  final ValueChanged<int> onSelect;

  @override
  State<BlockChips> createState() => _BlockChipsState();
}

class _BlockChipsState extends State<BlockChips> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(BlockChips old) {
    super.didUpdateWidget(old);
    // The anchor can arrive after the first frame (watch progress loads).
    if (old.selected != widget.selected) _reveal(animate: true);
  }

  void _reveal({required bool animate}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final chip = _selected.currentContext;
        if (!mounted || chip == null) return;
        // Only the chips' own list: `Scrollable.ensureVisible` would move the
        // page to them too.
        Scrollable.maybeOf(chip)?.position.ensureVisible(
          chip.findRenderObject()!,
          alignment: 0.5,
          duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
        );
      });

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: DesktopRowScroller(
      arrowInset: 0,
      backdrop: context.palette.night,
      builder: (context, controller) => SingleChildScrollView(
        controller: controller,
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < widget.count; i++) ...[
              if (i > 0) const SizedBox(width: MarqueeSpace.s),
              FilterPill(
                key: i == widget.selected ? _selected : null,
                label: widget.label(i),
                selected: i == widget.selected,
                onTap: () => widget.onSelect(i),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// An episode row's big number: "07", "112", "1179".
String _numeralText(Episode e) => '${e.numbering.first}'.padLeft(2, '0');

/// How wide the number column is: it fits the widest number in [shown], so
/// 3- and 4-digit numbers (One Piece) stay on one line and rows line up.
double episodeNumeralWidth(BuildContext context, List<Episode> shown) {
  // Merged like the row's Text merges it, or the measure comes up short.
  final style = DefaultTextStyle.of(context).style
      .merge(MarqueeText.of(context).numeral);
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  return shown.fold<double>(52, (widest, e) {
    final painter = TextPainter(
      text: TextSpan(text: _numeralText(e), style: style),
      maxLines: 1,
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return math.max(widest, width);
  });
}

/// One episode: its big number, its label and how far it was watched.
class EpisodeRow extends StatelessWidget {
  const EpisodeRow({
    super.key,
    required this.episode,
    required this.numeralWidth,
    required this.onTap,
    this.menu,
    this.progress,
    this.current = false,
    this.trailing,
    this.onMenu,
    this.file,
    this.problem,
  });

  final FutureOr<List<ContextMenuItem>> Function()? menu;

  /// A long press (Details and Downloads: the picker).
  final VoidCallback? onMenu;

  /// Downloads: the file ("1080p", "184 MB") in place of the length, with
  /// whether it was watched. In parts: joined twice, they swap in Arabic.
  final List<String>? file;

  /// Downloads: what's wrong with the file, in `ember`, instead.
  final String? problem;
  final Episode episode;
  final Widget? trailing;
  final WatchProgress? progress;
  final bool current;
  final double numeralWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final numbering = episode.numbering;
    final duration = episode.duration;
    final progress = this.progress;
    final finished = progress?.isFinished ?? false;
    final started = progress != null && !finished;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
      child: Pressable(
        onTap: onTap,
        onLongPress: onMenu,
        onSecondaryTap: onMenu,
        menu: menu,
        borderRadius: const BorderRadius.all(MarqueeRadius.card),
        builder: (context, s) => StateLayer(
          states: s,
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: numeralWidth,
                  child: Text(
                    _numeralText(episode),
                    maxLines: 1,
                    softWrap: false,
                    style: text.numeral.copyWith(
                      color: started
                          ? context.palette.bulb
                          : finished
                          ? context.palette.cream
                          : context.palette.dustDim,
                    ),
                  ),
                ),
                const SizedBox(width: MarqueeSpace.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              episodeLabel(l10n, numbering),
                              style: current
                                  ? text.label.copyWith(
                                      color: context.palette.bulb,
                                    )
                                  : text.label,
                            ),
                          ),
                          if (numbering.isFinale) ...[
                            const SizedBox(width: MarqueeSpace.s),
                            _Badge(l10n.finalEpisode),
                          ],
                        ],
                      ),
                      if (problem case final problem?)
                        Text(
                          problem,
                          style: text.caption.copyWith(
                            color: context.palette.ember,
                          ),
                        )
                      else if (file case final file?)
                        Text(
                          context.joinMeta([
                            ...file,
                            if (started) minutesLeft(l10n, progress.remaining),
                            if (finished) l10n.episodeWatched,
                          ]),
                          style: text.caption,
                        )
                      else if (started)
                        Text(
                          minutesLeft(l10n, progress.remaining),
                          style: text.caption,
                        )
                      else if (duration != null)
                        Text(
                          formatDuration(l10n, duration),
                          style: text.caption,
                        ),
                      if (started) ...[
                        const SizedBox(height: MarqueeSpace.xs),
                        ProgressLine(value: progress.fraction),
                      ],
                    ],
                  ),
                ),
                if (current)
                  Icon(Icons.play_arrow, size: 22, color: context.palette.bulb),
                if (trailing == null && finished && !current)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 20,
                    color: context.palette.bulb,
                    semanticLabel: l10n.watched,
                  ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 5,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: context.palette.velvetStrong),
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Text(
        text.arabic ? label : label.toUpperCase(),
        style: text.caption.copyWith(
          fontSize: 10,
          color: context.palette.cream,
          letterSpacing: text.arabic ? 0 : 0.6,
        ),
      ),
    );
  }
}
