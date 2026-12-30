import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/media_text.dart';
import '../../core/storage/preferences.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/library_repository.dart';
import '../../features/details/details_providers.dart';
import '../../features/details/episode_view.dart';
import '../../features/player/player_controller.dart';
import '../../features/player/player_labels.dart';
import '../../features/player/sync_hold.dart';
import '../../features/settings/settings_labels.dart'
    show subtitleBackgroundLabel, subtitlePositionLabel, subtitleSizeLabel;
import '../focus/tv_focusable.dart';
import '../focus/tv_panel.dart';
import '../focus/tv_zone.dart';
import '../screens/details/tv_episodes.dart';
import '../theme/tv_space.dart';
import '../theme/tv_text.dart';
import '../tv_keys.dart';
import '../widgets/tv_focus_look.dart';
import '../widgets/tv_list_row.dart';

/// The player's panels sit over the video, which keeps playing: a 50%
/// veil (the Subtitles design).
const double tvPlayerScrim = 0.5;

/// The pickers' width (the Subtitles design).
const double tvPlayerPanelWidth = 360;

/// Subtitles (the TV Subtitles design, plus Sync, owner's choice 2026-11-20):
/// one row per track with the current one checked, then with a track on a
/// Size row (−, the size, +; the Settings value, seen on the video at once),
/// a Sync row (−, the delay, +, Reset; − and + repeat while OK is held) and
/// Direction, Background and Position, whose OK steps through their choices
/// (a styled track has only Direction). It follows the session live: these change in place and the
/// panel stays; picking a track closes it. Returns true when a track was
/// picked.
Future<bool?> showTvSubtitlePanel(
  BuildContext context,
  PlaybackRequest request,
) => showTvSidePanel<bool>(
  context,
  width: tvPlayerPanelWidth,
  scrim: tvPlayerScrim,
  builder: (_, _) => _SubtitlePanel(request: request),
);

class _SubtitlePanel extends ConsumerWidget {
  const _SubtitlePanel({required this.request});

  final PlaybackRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final provider = playerControllerProvider(request);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final options = state.subtitles;
    final current = options.indexOf(state.subtitle);
    final delay = state.subtitleDelay;
    final (size, background, position) = ref.watch(
      settingsProvider.select(
        (s) => (s.subtitleSize, s.subtitleBackground, s.subtitlePosition),
      ),
    );
    final settings = ref.read(settingsProvider.notifier);
    // At the last size a button does nothing, but keeps the focus.
    void resize(int by) {
      if (size.step(by) case final to?) {
        settings.setSubtitleSize(to);
      }
    }

    /// A row whose OK steps through its choices.
    Widget choice(int index, String label, String value, VoidCallback next) =>
        TvListRow(index: index, label: label, value: value, onSelect: next);

    final title = l10n.playerSubtitles;
    final heading = text.caption.withWeight(FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text.arabic ? title : title.toUpperCase(), style: text.panelTitle),
        const SizedBox(height: 18),
        // One list: the tracks, then what changes in place. Not the panel's
        // own scroll view (`TvScreen`), which would bring each row to the
        // top: this one moves only as far as it must.
        Expanded(
          child: SingleChildScrollView(
            // Room for the buttons' ring, which the list clips.
            padding: const EdgeInsets.symmetric(
              vertical: 4,
              horizontal: TvFocusStyle.buttonOutset,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TvZone.column(
                  order: 0,
                  initial: true,
                  initialIndex: current < 0 ? 0 : current,
                  keyline: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, option) in options.indexed) ...[
                        if (i > 0) const SizedBox(height: 8),
                        TvListRow(
                          index: i,
                          label: subtitleLabel(l10n, option),
                          selected: i == current,
                          onSelect: () {
                            controller.selectSubtitle(option);
                            Navigator.of(context).pop(true);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                if (!state.subtitle.isOff) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.playerSubtitleSize,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: heading,
                        ),
                      ),
                      // Smaller on the left in both languages, like Sync
                      // below it.
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TvZone.row(
                          order: 1,
                          keyline: 0,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _StepButton(
                                index: 0,
                                icon: Icons.remove,
                                label: l10n.playerSizeSmaller,
                                atEnd: size.step(-1) == null,
                                onSelect: () => resize(-1),
                              ),
                              SizedBox(
                                width: 104,
                                child: Text(
                                  subtitleSizeLabel(l10n, size),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  textDirection: Directionality.of(context),
                                  style: text.label,
                                ),
                              ),
                              _StepButton(
                                index: 1,
                                icon: Icons.add,
                                label: l10n.playerSizeBigger,
                                atEnd: size.step(1) == null,
                                onSelect: () => resize(1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(l10n.playerSubtitleSync, style: heading),
                  const SizedBox(height: 10),
                  // A number line: earlier on the left in both languages,
                  // like the seek bar (PLAYER.md §2).
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TvZone.row(
                      order: 2,
                      keyline: 0,
                      child: Row(
                        children: [
                          _SyncButton(
                            index: 0,
                            icon: Icons.remove,
                            label: l10n.playerSyncEarlier,
                            later: false,
                            onStep: controller.nudgeSubtitleDelay,
                          ),
                          SizedBox(
                            width: 72,
                            child: Text(
                              l10n.playerSyncSeconds(delayLabel(delay)),
                              textAlign: TextAlign.center,
                              textDirection: Directionality.of(context),
                              style: text.label.copyWith(
                                color: delay == Duration.zero
                                    ? context.palette.cream
                                    : context.palette.bulb,
                              ),
                            ),
                          ),
                          _SyncButton(
                            index: 1,
                            icon: Icons.add,
                            label: l10n.playerSyncLater,
                            later: true,
                            onStep: controller.nudgeSubtitleDelay,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _TextButton(
                                index: 2,
                                label: l10n.playerSyncReset,
                                enabled: delay != Duration.zero,
                                onSelect: () =>
                                    controller.setSubtitleDelay(Duration.zero),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TvZone.column(
                    order: 3,
                    keyline: 0,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        choice(
                          0,
                          l10n.playerSubtitleDirection,
                          subtitleDirectionLabel(l10n, state.subtitleDirection),
                          controller.nextSubtitleDirection,
                        ),
                        // Styled tracks bring their own.
                        if (!state.subtitle.isStyled) ...[
                          const SizedBox(height: 8),
                          choice(
                            1,
                            l10n.playerSubtitleBackground,
                            subtitleBackgroundLabel(l10n, background),
                            () =>
                                settings.setSubtitleBackground(background.next),
                          ),
                          const SizedBox(height: 8),
                          choice(
                            2,
                            l10n.playerSubtitlePosition,
                            subtitlePositionLabel(l10n, position),
                            () => settings.setSubtitlePosition(position.next),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(l10n.tvBackCloses, style: text.caption),
      ],
    );
  }
}

/// − or + of the Size and Sync rows: a 48 `boothRaised` circle, its icon
/// `dustDim` when it can't go further.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.index,
    required this.icon,
    required this.label,
    required this.onSelect,
    this.atEnd = false,
    this.onKey,
  });

  final int index;
  final IconData icon;
  final String label;
  final bool atEnd;
  final VoidCallback onSelect;
  final KeyEventResult Function(KeyEvent event)? onKey;

  @override
  Widget build(BuildContext context) => TvFocusable(
    index: index,
    label: label,
    onKey: onKey,
    onSelect: onSelect,
    builder: (context, focused) => TvRing(
      on: focused,
      radius: TvRing.pill,
      gap: TvFocusStyle.buttonGap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.palette.boothRaised,
          border: Border.all(
            color: focused
                ? context.palette.velvetStrong
                : context.palette.velvet,
          ),
        ),
        child: Icon(
          icon,
          size: 22,
          color: atEnd ? context.palette.dustDim : context.palette.cream,
        ),
      ),
    ),
  );
}

/// − or + of Sync: a press is one step, as on any button; held, it repeats
/// ([SyncHold]).
class _SyncButton extends StatefulWidget {
  const _SyncButton({
    required this.index,
    required this.icon,
    required this.label,
    required this.later,
    required this.onStep,
  });

  final int index;
  final IconData icon;
  final String label;
  final bool later;
  final void Function(Duration step) onStep;

  @override
  State<_SyncButton> createState() => _SyncButtonState();
}

class _SyncButtonState extends State<_SyncButton> {
  late final _hold = SyncHold((step) => widget.onStep(step));

  KeyEventResult _onKey(KeyEvent event) {
    if (!tvSelectKeys.contains(event.logicalKey)) {
      // An arrow moves the focus away, and OK comes up somewhere else.
      if (event is KeyDownEvent) _hold.stop();
      return KeyEventResult.ignored;
    }
    switch (event) {
      case KeyDownEvent():
        _hold.start(later: widget.later);
      case KeyUpEvent():
        // Letting go of a held button isn't a press too.
        if (_hold.stop()) return KeyEventResult.handled;
      case KeyRepeatEvent():
        break;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _hold.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _StepButton(
    index: widget.index,
    icon: widget.icon,
    label: widget.label,
    onKey: _onKey,
    onSelect: () =>
        widget.onStep(widget.later ? SyncHold.step : -SyncHold.step),
  );
}

/// Reset: a `bulb` text button, `dustDim` (and skipped) at 0.
class _TextButton extends StatelessWidget {
  const _TextButton({
    required this.index,
    required this.label,
    required this.enabled,
    required this.onSelect,
  });

  final int index;
  final String label;
  final bool enabled;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => TvFocusable(
    index: index,
    label: label,
    enabled: enabled,
    onSelect: onSelect,
    builder: (context, focused) => TvRing(
      on: focused,
      radius: TvRing.pill,
      gap: TvFocusStyle.buttonGap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: focused ? context.palette.boothRaised : null,
          shape: const StadiumBorder(),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MarqueeTvText.of(context).label.copyWith(
            color: enabled ? context.palette.bulb : context.palette.dustDim,
          ),
        ),
      ),
    ),
  );
}

/// The series' episodes without leaving the player (PLAYER.md §7.7): the
/// Details panes (seasons beside episodes, blocks of 50) in a wide panel,
/// opened on the episode playing. Returns the episode picked.
Future<Episode?> showTvEpisodesPanel(
  BuildContext context, {
  required PlaybackRequest request,
  required String currentId,
  required List<Episode> episodes,
}) => showTvSidePanel<Episode>(
  context,
  width: 620,
  scrim: tvPlayerScrim,
  builder: (context, scroll) => _EpisodesPanel(
    request: request,
    currentId: currentId,
    episodes: episodes,
  ),
);

class _EpisodesPanel extends ConsumerStatefulWidget {
  const _EpisodesPanel({
    required this.request,
    required this.currentId,
    required this.episodes,
  });

  final PlaybackRequest request;
  final String currentId;
  final List<Episode> episodes;

  @override
  ConsumerState<_EpisodesPanel> createState() => _EpisodesPanelState();
}

class _EpisodesPanelState extends ConsumerState<_EpisodesPanel> {
  int? _season;
  int? _block;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final series = widget.request.item;
    final id = series.seriesId;
    // The player's own list: it has the downloaded ones without Cinemana, and
    // stays as it was while the panel is open, so the focus keeps its row
    // (docs/OFFLINE.md O8).
    final all = widget.episodes.isNotEmpty
        ? widget.episodes
        : ref.watch(episodesProvider(id)).value ?? const <Episode>[];
    final watched =
        ref.watch(seriesProgressProvider(id)).value ??
        const <String, WatchProgress>{};
    final view = EpisodeView(
      all,
      watched,
      currentId: widget.currentId,
      season: _season,
      block: _block,
    );
    final title = l10n.episodesHeading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text.arabic ? title : title.toUpperCase(), style: text.panelTitle),
        const SizedBox(height: 6),
        Text(
          context.titleOf(series),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.caption,
        ),
        const SizedBox(height: 14),
        Expanded(
          child: all.isEmpty
              ? const SizedBox.shrink()
              : TvEpisodes(
                  order: 0,
                  series: series,
                  all: all,
                  view: view,
                  watched: watched,
                  downloads: false,
                  initial: true,
                  heading: false,
                  edge: 0,
                  seasonsWidth: 150,
                  height: double.infinity,
                  currentId: widget.currentId,
                  onPlay: (e) => Navigator.of(context).pop(e),
                  onSelect: (season, block) {
                    if (season == view.season && block == view.block) return;
                    setState(() {
                      _season = season;
                      _block = block;
                    });
                  },
                ),
        ),
        const SizedBox(height: 12),
        Text(l10n.tvBackCloses, style: text.caption),
      ],
    );
  }
}
