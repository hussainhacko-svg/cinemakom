import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/theme/marquee_theme.dart';
import '../../../app/widgets/media_text.dart';
import '../../../core/platform/platform_info.dart';
import '../player_controller.dart';
import '../player_state.dart';
import '../quality.dart';
import '../player_labels.dart';
import 'chip_menus.dart' show anchorOf;
import 'seek_bar.dart';

/// Opens a chip's menu under [anchor] (the chip's place on screen).
typedef MenuOpener = void Function(Rect anchor);

/// The player's controls over a 60% `night` scrim (DESIGN.md §8):
/// - top: back, title and episode, then the subtitle, quality, speed and fit
///   chips (one "⋯" chip below [narrowWidth]);
/// - centre: back 10 s, play/pause, forward 10 s;
/// - bottom: elapsed time, the seek bar, remaining time, then Episodes and
///   Next episode for a series.
///
/// The seek row and the centre buttons keep their physical layout in
/// Arabic (PLAYER.md §2); the top bar follows the text direction.
class ControlsOverlay extends StatelessWidget {
  const ControlsOverlay({
    super.key,
    required this.state,
    required this.controller,
    required this.busy,
    required this.onBack,
    required this.onSubtitles,
    required this.onQuality,
    required this.onSpeed,
    required this.onFit,
    required this.onMore,
    required this.onScrub,
    this.hidden = false,
    this.onEpisodes,
    this.trailing = const [],
  });

  final PlayerState state;
  final PlayerController controller;

  /// Loading or buffering: the play button makes room for the loader.
  final bool busy;

  /// Faded out (or fading): the clocks and the seek bar stand still.
  final bool hidden;
  final VoidCallback onBack;
  final MenuOpener onSubtitles;
  final MenuOpener onQuality;
  final MenuOpener onSpeed;

  /// Cycles Fit → Fill → Stretch (PLAYER.md §7.4).
  final VoidCallback onFit;

  /// The "⋯" chip on narrow screens.
  final MenuOpener onMore;
  final ValueChanged<Duration?> onScrub;

  /// Opens the Episodes panel (series only).
  final VoidCallback? onEpisodes;

  /// Extra top-bar buttons (fullscreen on desktop, the lock on mobile).
  final List<Widget> trailing;

  static const _seekStep = Duration(seconds: 10);

  /// Below this width the chips fold into one "⋯" chip (PLAYER.md §8).
  static const narrowWidth = 480.0;

  /// The bottom bar's buttons are this tall at least, with
  /// [MarqueeSpace.s] under them (inside the safe area).
  static const bottomBarHeight = 44.0;

  /// The controls' side margins for a screen [width].
  static double gutterFor(double width) =>
      width >= 600 ? MarqueeSpace.xxxl : MarqueeSpace.l;

  /// The room a note or the "Resuming from" pill needs at the bottom to
  /// sit above the seek bar and its clocks, which grow with the text size.
  static double noteClearance(BuildContext context) =>
      MarqueeSpace.s + _line(context) + MarqueeSpace.m;

  /// The play button's size.
  static const _playSize = 76.0;

  /// Where subtitles fit while the controls show, as distances from the
  /// bottom: from above the seek bar up to the play button, which is
  /// centred between the two bars.
  static ({double bottom, double top}) subtitleRoom(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    // The title, and an episode's line under it.
    final titles = scaler.scale(18) * 1.3 + scaler.scale(12) * 1.35;
    final topBar = MarqueeSpace.m + (titles > 44 ? titles : 44);
    final bottomBar = MarqueeSpace.s + _line(context);
    final between =
        MediaQuery.sizeOf(context).height - safe.vertical - topBar - bottomBar;
    return (
      bottom: safe.bottom + noteClearance(context),
      top: safe.bottom + bottomBar + (between - _playSize) / 2,
    );
  }

  /// A row of 44 dp buttons, or a line of label text if that's taller.
  static double _line(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).scale(14) * 1.2;
    return text > bottomBarHeight ? text : bottomBarHeight;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final gutter = gutterFor(width);
    final item = state.details?.item ?? state.request.item;
    final episode = state.episode;
    final subtitleLine = episode == null
        ? null
        : '${l10n.seasonNumber(episode.season)} · '
              '${episodeLabel(l10n, episode.numbering)}';
    final quality = state.quality;
    final next = state.nextEpisode;

    final topBar = Row(
      children: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back, size: 24),
          style: playerButtonStyle(
            IconButton.styleFrom(
              foregroundColor: context.palette.cream,
              fixedSize: const Size.square(44),
            ),
            PlayerButtonLook.bare,
            palette: context.palette,
          ),
        ),
        const SizedBox(width: MarqueeSpace.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.titleOf(item),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.title.copyWith(fontSize: 18),
              ),
              if (subtitleLine != null) Text(subtitleLine, style: text.caption),
            ],
          ),
        ),
        const SizedBox(width: MarqueeSpace.s),
        if (width < narrowWidth)
          _Chip(
            icon: Icons.more_horiz,
            tooltip: l10n.playerMore,
            onPressed: onMore,
          )
        else ...[
          _Chip(
            icon: Icons.subtitles_outlined,
            label: subtitleLabel(l10n, state.subtitle),
            tooltip: l10n.playerSubtitles,
            onPressed: state.subtitles.length > 1 ? onSubtitles : null,
          ),
          if (quality != null)
            _Chip(
              label: qualityChipLabel(quality),
              tooltip: l10n.playerQuality,
              onPressed: state.sources.length > 1 ? onQuality : null,
            ),
          _Chip(
            label: speedLabel(state.speed),
            tooltip: l10n.playerSpeed,
            onPressed: onSpeed,
          ),
          _Chip(
            icon: fitIcon(state.fit),
            tooltip: l10n.playerScreenFit,
            onPressed: (_) => onFit(),
          ),
        ],
        ...trailing,
      ],
    );

    final ended = state.phase == PlayerPhase.ended;
    final centre = Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _SeekButton(
            icon: Icons.replay_10,
            tooltip: l10n.playerSeekBack,
            onPressed: () => controller.seekBy(-_seekStep),
          ),
          const SizedBox(width: 56),
          SizedBox.square(
            dimension: _playSize,
            child: busy
                ? null
                : IconButton(
                    tooltip: state.playing ? l10n.playerPause : l10n.play,
                    onPressed: controller.togglePlay,
                    style: playerButtonStyle(
                      IconButton.styleFrom(
                        backgroundColor: context.palette.bulbFill,
                        foregroundColor: context.palette.onBulb,
                        hoverColor: context.palette.bulbBright,
                        fixedSize: const Size.square(_playSize),
                      ),
                      PlayerButtonLook.primary,
                      palette: context.palette,
                    ),
                    icon: Icon(
                      ended
                          ? Icons.replay
                          : state.playing
                          ? Icons.pause
                          : Icons.play_arrow,
                      size: 40,
                    ),
                  ),
          ),
          const SizedBox(width: 56),
          _SeekButton(
            icon: Icons.forward_10,
            tooltip: l10n.playerSeekForward,
            onPressed: () => controller.seekBy(_seekStep),
          ),
        ],
      ),
    );

    final clockStyle = text.label.copyWith(color: context.palette.cream);
    final bottomBar = Row(
      children: [
        Expanded(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                PlayerClock(
                  position: controller.position,
                  duration: state.duration,
                  hidden: hidden,
                  style: clockStyle,
                ),
                const SizedBox(width: MarqueeSpace.m),
                Expanded(
                  child: SeekBar(
                    // Hidden, it stands still like the clocks: a redraw
                    // nobody sees still presents the whole window.
                    position: hidden
                        ? AlwaysStoppedAnimation(controller.position.value)
                        : controller.position,
                    buffered: hidden
                        ? AlwaysStoppedAnimation(controller.buffered.value)
                        : controller.buffered,
                    duration: state.duration,
                    onSeek: controller.seek,
                    onScrub: onScrub,
                    preview: state.seekPreview,
                    aspectRatio: state.aspectRatio,
                    semanticLabel: l10n.playerSeekBar,
                  ),
                ),
                const SizedBox(width: MarqueeSpace.m),
                PlayerClock(
                  position: controller.position,
                  duration: state.duration,
                  remaining: true,
                  hidden: hidden,
                  style: clockStyle.copyWith(color: context.palette.dust),
                ),
              ],
            ),
          ),
        ),
        if (onEpisodes case final open? when state.episodes.length > 1) ...[
          const SizedBox(width: MarqueeSpace.l),
          TextButton.icon(
            onPressed: open,
            icon: const Icon(Icons.video_library_outlined, size: 22),
            label: Text(l10n.episodesHeading),
            style: playerButtonStyle(
              TextButton.styleFrom(
                foregroundColor: context.palette.cream,
                minimumSize: const Size(44, 44),
              ),
              PlayerButtonLook.bare,
              palette: context.palette,
            ),
          ),
        ],
        if (next != null) ...[
          const SizedBox(width: MarqueeSpace.s),
          TextButton.icon(
            onPressed: () => controller.playEpisode(next),
            icon: const Icon(Icons.skip_next_outlined, size: 22),
            iconAlignment: IconAlignment.end,
            label: Text(
              state.skipsToNext ? l10n.playerNextDownloaded : l10n.nextEpisode,
            ),
            style: playerButtonStyle(
              TextButton.styleFrom(
                foregroundColor: context.palette.cream,
                minimumSize: const Size(44, 44),
              ),
              PlayerButtonLook.bare,
              palette: context.palette,
            ),
          ),
        ],
      ],
    );

    return ColoredBox(
      color: context.palette.night.withValues(alpha: 0.6),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            gutter,
            MarqueeSpace.m,
            gutter,
            MarqueeSpace.s,
          ),
          child: Column(
            children: [
              topBar,
              Expanded(child: Center(child: centre)),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: bottomBarHeight),
                child: bottomBar,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An outlined pill in the top bar (subtitles, quality, speed, fit).
class _Chip extends StatelessWidget {
  const _Chip({this.icon, this.label, required this.tooltip, this.onPressed});

  final IconData? icon;
  final String? label;
  final String tooltip;
  final MenuOpener? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = playerButtonStyle(
      TextButton.styleFrom(
        backgroundColor: context.palette.booth,
        foregroundColor: context.palette.cream,
        disabledForegroundColor: context.palette.dust,
        side: BorderSide(color: context.palette.velvet),
        shape: const StadiumBorder(),
        minimumSize: const Size(44, 44),
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: label == null ? 0 : MarqueeSpace.l,
        ),
        textStyle: MarqueeText.of(context).label.copyWith(fontSize: 15),
      ),
      PlayerButtonLook.chip,
      palette: context.palette,
    );
    final text = label;
    final glyph = icon;
    final open = onPressed;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: MarqueeSpace.s),
      child: Tooltip(
        message: tooltip,
        child: Builder(
          builder: (context) {
            final onPressed = open == null
                ? null
                : () => open(anchorOf(context));
            return text == null
                ? TextButton(
                    onPressed: onPressed,
                    style: style,
                    child: Icon(glyph, size: 20),
                  )
                : glyph == null
                ? TextButton(
                    onPressed: onPressed,
                    style: style,
                    child: Text(text),
                  )
                : TextButton.icon(
                    onPressed: onPressed,
                    style: style,
                    icon: Icon(glyph, size: 18),
                    label: Text(text),
                  );
          },
        ),
      ),
    );
  }
}

class _SeekButton extends StatelessWidget {
  const _SeekButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon, size: 36),
    style: playerButtonStyle(
      IconButton.styleFrom(
        foregroundColor: context.palette.cream,
        fixedSize: const Size.square(56),
      ),
      PlayerButtonLook.bare,
      palette: context.palette,
    ),
  );
}

/// What a player control looks like, for [playerButtonStyle].
enum PlayerButtonLook {
  /// No fill, over the video (back, seek, Episodes, Next episode, Hide):
  /// an icon button's looks.
  bare,

  /// A `booth` pill or circle with a `velvet` border (the top bar's chips,
  /// Unlock, the side buttons): a chip's looks.
  chip,

  /// A `boothRaised` circle with a `velvet` border (the subtitle delay's
  /// steps).
  raised,

  /// A `booth` pill with a `cream` border (Skip intro).
  outlined,

  /// The `bulb` Play: the primary button's looks.
  primary,

  /// `bulb` text (Start over, the delay's Reset): the theme's text button.
  link,
}

/// [style] with the looks of DESIGN.md §5 on desktop (docs/DESKTOP.md
/// §4, K5): the player's controls hover and press like the app's buttons.
/// Phones keep [withFocusRing]'s ring and their ripple.
ButtonStyle playerButtonStyle(
  ButtonStyle style,
  PlayerButtonLook look, {
  MarqueePalette palette = MarqueePalette.marquee,
  bool? desktop,
}) {
  if (!(desktop ?? isDesktop)) {
    return withFocusRing(style, palette: palette);
  }
  final velvet = BorderSide(color: palette.velvet);
  final cream = BorderSide(color: palette.cream);
  return switch (look) {
    PlayerButtonLook.bare => withMarqueeStates(
      style,
      hovered: palette.boothRaised,
      pressed: palette.velvet,
      ring: palette.bulb,
      desktop: true,
    ),
    PlayerButtonLook.chip => withMarqueeStates(
      style,
      normal: palette.booth,
      hovered: palette.booth,
      pressed: palette.boothRaised,
      side: velvet,
      hoveredSide: cream,
      ring: palette.bulb,
      desktop: true,
    ),
    PlayerButtonLook.raised => withMarqueeStates(
      style,
      normal: palette.boothRaised,
      hovered: palette.boothRaised,
      pressed: palette.velvet,
      side: velvet,
      hoveredSide: cream,
      ring: palette.bulb,
      desktop: true,
    ),
    PlayerButtonLook.outlined => withMarqueeStates(
      style,
      normal: palette.booth,
      hovered: palette.boothRaised,
      pressed: palette.velvet,
      side: cream,
      ring: palette.bulb,
      desktop: true,
    ),
    PlayerButtonLook.primary => withMarqueeStates(
      style,
      normal: palette.bulbFill,
      hovered: palette.bulbBright,
      pressed: palette.bulbDeep,
      ring: palette.cream,
      desktop: true,
    ),
    // The theme's text button: `bulbBright` and underlined on hover.
    PlayerButtonLook.link => ButtonStyle(minimumSize: style.minimumSize),
  };
}

/// A 2 px `bulb` ring while the button has keyboard focus (DESIGN.md §5),
/// over the button's own border otherwise.
ButtonStyle withFocusRing(
  ButtonStyle style, {
  MarqueePalette palette = MarqueePalette.marquee,
}) {
  final focusColor = palette.bulb;
  final rest = style.side;
  return style.copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: focusColor, width: 2)
          : rest?.resolve(states),
    ),
  );
}

/// A round icon button in the top bar, styled like the chips.
class PlayerChipIcon extends StatelessWidget {
  const PlayerChipIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: MarqueeSpace.s),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: playerButtonStyle(
        IconButton.styleFrom(
          backgroundColor: context.palette.booth,
          foregroundColor: context.palette.cream,
          side: BorderSide(color: context.palette.velvet),
          fixedSize: const Size.square(44),
        ),
        PlayerButtonLook.chip,
        palette: context.palette,
      ),
    ),
  );
}
