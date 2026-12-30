import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/bulb_loader.dart';
import '../../app/widgets/error_view.dart';
import '../../app/widgets/media_image.dart';
import '../../app/widgets/media_text.dart';
import '../../core/network/api_exception.dart';
import '../../data/models/playback_models.dart';
import '../../features/player/player_labels.dart';
import '../../features/player/player_state.dart';
import '../../features/player/up_next.dart';
import '../focus/tv_zone.dart';
import '../theme/tv_space.dart';
import '../theme/tv_text.dart';
import '../widgets/tv_button.dart';
import 'tv_player_controls.dart';
import 'tv_seek.dart';

// What the TV player shows beside its controls: Up next, "Resuming from",
// the loader and why it can't play.

/// Where the row above the bar (Skip intro, Up next) sits from the bottom:
/// the safe area, the buttons, the seek row and their gaps (the Controls
/// design). The pinned ones sit there too, so they don't jump.
const double tvAboveBar = TvSpace.safeV + 64 + 20 + TvSeekTrack.height + 16;

/// "Up next · Season 2 · Episode 6" with Play now and Hide (PLAYER.md §7.7;
/// no TV artboard: built from the system sheet's pieces). During the
/// countdown a `bulb` line fills under the text; after 3 automatic episodes
/// it asks "Still watching?". Over the video (controls hidden) it's its own
/// zone [order] in the bottom end corner and takes the focus.
class TvUpNextCard extends StatelessWidget {
  const TvUpNextCard({
    super.key,
    required this.next,
    required this.posterUrl,
    required this.upNext,
    required this.skips,
    required this.onPlayNow,
    required this.onHide,
    this.order,
    this.autofocus = false,
    this.onKey,
  });

  final Episode next;
  final String? posterUrl;
  final UpNext upNext;

  /// Only the next downloaded one, not the next episode.
  final bool skips;
  final VoidCallback onPlayNow;
  final VoidCallback onHide;

  /// Set over the video: the card is a zone of its own there.
  final int? order;
  final bool autofocus;
  final KeyEventResult Function(KeyEvent event)? onKey;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final asking = upNext == UpNext.stillWatching;
    final still = MediaQuery.disableAnimationsOf(context);
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TvButton(
          index: order == null ? 1 : 0,
          primary: true,
          icon: Icons.play_arrow_rounded,
          label: l10n.playerPlayNow,
          autofocus: autofocus,
          onKey: onKey,
          onSelect: onPlayNow,
        ),
        const SizedBox(width: 10),
        TvButton(
          index: order == null ? 2 : 1,
          label: l10n.playerHide,
          onKey: onKey,
          onSelect: onHide,
        ),
      ],
    );
    final card = Container(
      constraints: const BoxConstraints(maxWidth: 480),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.palette.booth,
        border: Border.all(color: context.palette.velvet),
        borderRadius: const BorderRadius.all(MarqueeRadius.card),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 88,
            height: 50,
            child: MediaImage(
              url: next.imageUrl ?? posterUrl,
              borderRadius: const BorderRadius.all(Radius.circular(6)),
            ),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  asking
                      ? l10n.playerStillWatching
                      : skips
                      ? l10n.playerNextDownloaded
                      : l10n.playerUpNext,
                  style: asking
                      ? text.title
                      : text.eyebrow.copyWith(
                          letterSpacing: text.arabic ? 0 : null,
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${l10n.seasonNumber(next.season)} · '
                  '${episodeLabel(l10n, next.numbering)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: asking ? text.caption : text.label,
                ),
                if (upNext == UpNext.countdown) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 160,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: still ? Duration.zero : upNextCountdown,
                      builder: (context, value, _) => ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: value,
                          minHeight: 3,
                          color: context.palette.bulb,
                          backgroundColor: context.palette.velvet,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                buttons,
              ],
            ),
          ),
        ],
      ),
    );
    final zone = order;
    if (zone == null) return card;
    return PositionedDirectional(
      end: TvSpace.safeH,
      bottom: tvAboveBar,
      child: TvZone.row(order: zone, keyline: 0, child: card),
    );
  }
}

/// "Resuming from 14:32", and with the controls Start over (PLAYER.md §7.6).
class TvResumedNote extends StatelessWidget {
  const TvResumedNote({super.key, required this.from, this.onStartOver});

  final Duration from;
  final VoidCallback? onStartOver;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final onStartOver = this.onStartOver;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: tvVeilOf(context),
            shape: const StadiumBorder(),
          ),
          child: Text(
            l10n.playerResumingFrom(formatClock(from)),
            style: text.label.withWeight(FontWeight.w500),
          ),
        ),
        if (onStartOver != null) ...[
          const SizedBox(width: 10),
          TvPlayerPill(
            index: 0,
            label: l10n.playerStartOver,
            onSelect: onStartOver,
          ),
        ],
      ],
    );
  }
}

class TvPlayerBusy extends StatelessWidget {
  const TvPlayerBusy({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BulbLoader(semanticLabel: AppLocalizations.of(context).loading),
          if (label != null) ...[
            const SizedBox(height: 16),
            Text(label, style: MarqueeTvText.of(context).label),
          ],
        ],
      ),
    );
  }
}

/// Why it can't play, with Try again (focused) and Back; a title with no
/// streams has Back alone, since trying again can't help (PLAYER.md §6).
class TvPlayerFailure extends StatelessWidget {
  const TvPlayerFailure({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onBack,
  });

  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final error = this.error;
    final unavailable = error == PlayerFailure.unavailable;
    final style = MarqueeTvText.of(context).body
        .copyWith(color: context.palette.creamSoft);
    final message = unavailable ? l10n.playerUnavailable : l10n.playerFailed;
    return ColoredBox(
      color: context.palette.night.withValues(alpha: 0.72),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error is ApiException)
                ErrorText(error, textAlign: TextAlign.center, style: style)
              else
                Text(message, textAlign: TextAlign.center, style: style),
              const SizedBox(height: 24),
              TvZone.row(
                order: 20,
                keyline: 0,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!unavailable) ...[
                      TvButton(
                        index: 0,
                        primary: true,
                        autofocus: true,
                        label: l10n.retry,
                        onSelect: onRetry,
                      ),
                      const SizedBox(width: 12),
                    ],
                    TvButton(
                      index: 1,
                      autofocus: unavailable,
                      label: l10n.tvBack,
                      onSelect: onBack,
                    ),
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
