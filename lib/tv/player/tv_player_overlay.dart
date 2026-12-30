import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/media_text.dart';
import '../../data/models/playback_request.dart';
import '../../features/player/player_controller.dart';
import '../../features/player/player_labels.dart';
import '../../features/player/player_state.dart';
import '../../features/player/quality.dart';
import '../../features/player/up_next.dart';
import '../focus/tv_focusable.dart';
import '../focus/tv_zone.dart';
import '../theme/tv_space.dart';
import '../theme/tv_text.dart';
import 'tv_player_cards.dart';
import 'tv_player_controls.dart';
import 'tv_seek.dart';

/// The controls (the Controls design) over a 62% `night` veil, inside the
/// safe area: zones 10 (chips), 11 (the row above the bar), 12 (the seek
/// bar) and 13 (the buttons, a split).
class TvPlayerOverlay extends StatelessWidget {
  const TvPlayerOverlay({
    super.key,
    required this.request,
    required this.state,
    required this.controller,
    required this.scrub,
    required this.visible,
    required this.upNext,
    required this.intro,
    required this.resumed,
    required this.onSubtitles,
    required this.onQuality,
    required this.onSpeed,
    required this.onFit,
    required this.onEpisodes,
    required this.onBarKey,
    required this.onBarOk,
  });

  final PlaybackRequest request;
  final PlayerState state;
  final PlayerController controller;
  final TvScrub scrub;

  /// Whether they show: only then does the bar have its bubble, and do the
  /// clocks and the bar follow the video ([_position]).
  final bool visible;

  /// What stands above the bar.
  final bool upNext;
  final bool intro;
  final bool resumed;

  final VoidCallback onSubtitles;
  final VoidCallback onQuality;
  final VoidCallback onSpeed;
  final VoidCallback onFit;
  final VoidCallback onEpisodes;
  final KeyEventResult Function(KeyEvent event) onBarKey;
  final VoidCallback onBarOk;

  /// Hidden, they stand still: a redraw nobody sees still presents the whole
  /// window over the film, up to ten times a second (docs/TV.md §9).
  ValueListenable<Duration> get _position => visible
      ? controller.position
      : AlwaysStoppedAnimation(controller.position.value);
  ValueListenable<Duration> get _buffered => visible
      ? controller.buffered
      : AlwaysStoppedAnimation(controller.buffered.value);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final episode = state.episode;
    // What OK should do is the next episode: this one has ended, "Still
    // watching?", or a later episode offered while paused.
    final waiting =
        upNext &&
        (state.phase == PlayerPhase.ended ||
            state.upNext == UpNext.stillWatching ||
            (state.upNext == UpNext.offer && !state.playing));
    final quality = state.quality;
    final series = request.isSeries;
    final next = state.nextEpisode;
    final timeStyle = text.caption
        .copyWith(fontSize: 15, color: context.palette.cream)
        .withWeight(FontWeight.w500);
    return ColoredBox(
      color: context.palette.night.withValues(alpha: 0.62),
      child: Padding(
        padding: TvSpace.safe,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.titleOf(state.details?.item ?? request.item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.title.copyWith(fontSize: 20, height: 1.25),
                      ),
                      if (episode != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${l10n.seasonNumber(episode.season)} · '
                          '${episodeLabel(l10n, episode.numbering)}',
                          style: text.caption.copyWith(
                            fontSize: 15,
                            color: context.palette.creamSoft,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                TvZone.row(
                  order: 10,
                  keyline: 0,
                  child: Row(
                    children: [
                      if (state.subtitles.length > 1)
                        TvPlayerChip(
                          index: 0,
                          icon: Icons.subtitles_outlined,
                          label: subtitleLabel(l10n, state.subtitle),
                          name: l10n.tvPlayerChip(
                            l10n.playerSubtitles,
                            subtitleLabel(l10n, state.subtitle),
                          ),
                          onSelect: onSubtitles,
                        ),
                      if (quality != null) ...[
                        const SizedBox(width: 10),
                        TvPlayerChip(
                          index: 1,
                          label: qualityChipLabel(quality),
                          name: l10n.tvPlayerChip(
                            l10n.playerQuality,
                            qualityChipLabel(quality),
                          ),
                          enabled: state.sources.length > 1,
                          onSelect: onQuality,
                        ),
                      ],
                      const SizedBox(width: 10),
                      TvPlayerChip(
                        index: 2,
                        label: speedLabel(state.speed),
                        name: l10n.tvPlayerChip(
                          l10n.playerSpeed,
                          speedLabel(state.speed),
                        ),
                        onSelect: onSpeed,
                      ),
                      const SizedBox(width: 10),
                      TvPlayerChip(
                        index: 3,
                        icon: fitIcon(state.fit),
                        label: fitLabel(l10n, state.fit),
                        name: l10n.tvPlayerChip(
                          l10n.playerScreenFit,
                          fitLabel(l10n, state.fit),
                        ),
                        onSelect: onFit,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Spacer(),
            // Above the bar: Start over at the start, Skip intro or Up next
            // at the end.
            TvZone.row(
              order: 11,
              keyline: 0,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (resumed)
                    TvResumedNote(
                      from: state.resumedFrom!,
                      onStartOver: controller.startOver,
                    ),
                  const Spacer(),
                  if (upNext)
                    TvUpNextCard(
                      next: next!,
                      posterUrl: request.item.posterUrl,
                      upNext: state.upNext,
                      skips: state.skipsToNext,
                      autofocus: waiting,
                      onPlayNow: controller.playNext,
                      onHide: controller.hideUpNext,
                    )
                  else if (intro)
                    TvPlayerPill(
                      index: 1,
                      label: l10n.playerSkipIntro,
                      outline: true,
                      onSelect: controller.skipIntro,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                children: [
                  _Clock(position: _position, scrub: scrub, style: timeStyle),
                  const SizedBox(width: 16),
                  Expanded(child: _seekBar(l10n)),
                  const SizedBox(width: 16),
                  _Clock(
                    position: _position,
                    scrub: scrub,
                    remainingOf: state.duration,
                    style: timeStyle.copyWith(color: context.palette.creamSoft),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            TvGroup.split(
              order: 13,
              child: Row(
                children: [
                  // A number line in both languages (PLAYER.md §2).
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TvZone.row(
                      order: 0,
                      initialIndex: 1,
                      keyline: 0,
                      child: Row(
                        children: [
                          TvRoundButton(
                            index: 0,
                            label: l10n.playerSeekBack,
                            icon: Icons.replay,
                            caption: '10',
                            onSelect: () =>
                                controller.seekBy(const Duration(seconds: -10)),
                          ),
                          const SizedBox(width: 18),
                          TvRoundButton(
                            index: 1,
                            primary: true,
                            autofocus: !waiting,
                            label: state.playing ? l10n.playerPause : l10n.play,
                            icon: state.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            onSelect: controller.togglePlay,
                          ),
                          const SizedBox(width: 18),
                          TvRoundButton(
                            index: 2,
                            label: l10n.playerSeekForward,
                            icon: Icons.replay,
                            flip: true,
                            caption: '10',
                            onSelect: () =>
                                controller.seekBy(const Duration(seconds: 10)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (series)
                    TvZone.row(
                      order: 1,
                      keyline: 0,
                      child: Row(
                        children: [
                          TvPlayerPill(
                            index: 0,
                            icon: Icons.notes_rounded,
                            label: l10n.episodesHeading,
                            onSelect: onEpisodes,
                          ),
                          const SizedBox(width: 18),
                          TvPlayerPill(
                            index: 1,
                            icon: Icons.skip_next_outlined,
                            iconAtEnd: true,
                            label: state.skipsToNext
                                ? l10n.playerNextDownloaded
                                : l10n.nextEpisode,
                            enabled: next != null,
                            onSelect: controller.playNext,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seekBar(AppLocalizations l10n) => TvZone.row(
    order: 12,
    keyline: 0,
    child: TvFocusable(
      index: 0,
      label: l10n.playerSeekBar,
      onKey: onBarKey,
      onSelect: onBarOk,
      builder: (context, focused) => TvSeekBar(
        position: _position,
        buffered: _buffered,
        duration: state.duration,
        scrub: scrub,
        preview: state.seekPreview,
        aspectRatio: state.aspectRatio,
        focused: focused,
        bubble: visible,
      ),
    ),
  );
}

/// Seeking with the controls hidden (the Watching design): no veil, the
/// frame over the bar, the times under it.
class TvWatchingSeek extends StatelessWidget {
  const TvWatchingSeek({
    super.key,
    required this.state,
    required this.controller,
    required this.scrub,
  });

  final PlayerState state;
  final PlayerController controller;
  final TvScrub scrub;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    start: TvSpace.safeH,
    end: TvSpace.safeH,
    bottom: TvSpace.safeV,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TvSeekBar(
          position: controller.position,
          buffered: controller.buffered,
          duration: state.duration,
          scrub: scrub,
          preview: state.seekPreview,
          aspectRatio: state.aspectRatio,
          overVideo: true,
        ),
        const SizedBox(height: 10),
        TvSeekTimes(scrub: scrub, duration: state.duration),
      ],
    ),
  );
}

/// The time beside the bar: where the video is (or the seek target), or
/// what's left ("−28:18") with [remainingOf]. Only this rebuilds as the
/// video plays.
class _Clock extends StatelessWidget {
  const _Clock({
    required this.position,
    required this.scrub,
    required this.style,
    this.remainingOf,
  });

  final ValueListenable<Duration> position;
  final TvScrub scrub;
  final TextStyle style;
  final Duration? remainingOf;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([position, scrub]),
    builder: (context, _) {
      final at = scrub.target ?? position.value;
      final total = remainingOf;
      return Text(formatClock(total == null ? at : at - total), style: style);
    },
  );
}
