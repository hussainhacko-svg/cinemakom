import 'dart:math' as math;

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
  });

  final String seriesId;
  final double gutter;

  /// Plays an episode (opens the player).
  final ValueChanged<Episode> onPlay;

  /// The season to open on (the one of the episode the list showed).
  final int? initialSeason;

  /// The episode playing now, marked in `bulb` (the player's panel).
  final String? currentId;

  /// Shown at the end of each row (Details: the download button).
  final Widget Function(Episode episode)? trailing;

  /// A row's right-click menu on desktop (Details: Play and Download,
  /// docs/DESKTOP.md §5.7).
  final List<ContextMenuItem> Function(Episode episode)? menu;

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

  @override
  Widget build(BuildContext context) {
    // A mark doesn't move the list to another season or block.
    ref.listen(episodeMarksProvider, (_, _) {
      _season = _view?.season ?? _season;
      _block = _view?.block ?? _block;
    });
    final l10n = AppLocalizations.of(context);
    final gutter = widget.gutter;
    final episodes = ref.watch(episodesProvider(widget.seriesId));
    final all = episodes.value ?? const <Episode>[];
    final watched =
        ref.watch(seriesProgressProvider(widget.seriesId)).value ?? const {};

    final Widget body;
    if (all.isEmpty) {
      body = episodes.hasError && !episodes.isLoading
          ? ErrorView(
              error: episodes.error!,
              onRetry: () => ref.invalidate(episodesProvider(widget.seriesId)),
              compact: true,
            )
          : episodes.isLoading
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
        season: _season,
        block: _block,
      );
      _view = view;
      final seasons = view.seasons;
      final season = view.season;
      final blocks = view.blocks;
      final block = view.block;
      final shown = view.shown;
      // The number column fits the widest number in the block, so 3- and
      // 4-digit numbers (One Piece) stay on one line and rows line up.
      // Merged like the row's Text merges it, or the measure comes up short.
      final numeralStyle = DefaultTextStyle.of(context).style
          .merge(MarqueeText.of(context).numeral);
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final numeralWidth = shown.fold<double>(52, (widest, e) {
        final painter = TextPainter(
          text: TextSpan(text: _numeralText(e), style: numeralStyle),
          maxLines: 1,
          textDirection: direction,
          textScaler: scaler,
        )..layout();
        final width = painter.width.ceilToDouble();
        painter.dispose();
        return math.max(widest, width);
      });
      String range(int b) {
        final (first, last) = view.range(b);
        return first == last ? '$first' : l10n.episodeRange(first, last);
      }

      Widget chips(int count, Widget Function(int i) chip) => SizedBox(
        height: 36,
        child: DesktopRowScroller(
          arrowInset: 0,
          backdrop: context.palette.night,
          builder: (context, controller) => ListView.separated(
            controller: controller,
            scrollDirection: Axis.horizontal,
            itemCount: count,
            separatorBuilder: (_, _) => const SizedBox(width: MarqueeSpace.s),
            itemBuilder: (_, i) => chip(i),
          ),
        ),
      );

      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (seasons.length > 1)
            chips(
              seasons.length,
              (i) => FilterPill(
                label: l10n.seasonNumber(seasons[i]),
                selected: seasons[i] == season,
                onTap: () => setState(() {
                  _season = seasons[i];
                  _block = null;
                }),
              ),
            ),
          if (blocks > 1) ...[
            if (seasons.length > 1) const SizedBox(height: MarqueeSpace.s),
            _BlockChips(
              key: ValueKey(season),
              count: blocks,
              selected: block,
              label: range,
              onSelect: (b) => setState(() => _block = b),
            ),
          ],
          if (widget.seasonAction case final action?) ...[
            const SizedBox(height: MarqueeSpace.m),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: action(view.inSeason, shown),
            ),
          ],
          const SizedBox(height: MarqueeSpace.m),
          for (final e in shown)
            _EpisodeRow(
              episode: e,
              progress: watched[e.id],
              current: e.id == widget.currentId,
              numeralWidth: numeralWidth,
              onTap: () => widget.onPlay(e),
              menu: switch (widget.menu) {
                final menu? => () => menu(e),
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

/// The range chips of a long season, built at once (a few dozen at most) so
/// the picked one can be scrolled into view: it can be far along (episode
/// 1,100 of One Piece).
class _BlockChips extends StatefulWidget {
  const _BlockChips({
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
  State<_BlockChips> createState() => _BlockChipsState();
}

class _BlockChipsState extends State<_BlockChips> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(_BlockChips old) {
    super.didUpdateWidget(old);
    // The anchor can arrive after the first frame (watch progress loads).
    if (old.selected != widget.selected) _reveal(animate: true);
  }

  void _reveal({required bool animate}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final chip = _selected.currentContext;
        if (!mounted || chip == null) return;
        Scrollable.ensureVisible(
          chip,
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

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    required this.numeralWidth,
    required this.onTap,
    this.menu,
    this.progress,
    this.current = false,
    this.trailing,
  });

  final List<ContextMenuItem> Function()? menu;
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
                      if (started)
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
