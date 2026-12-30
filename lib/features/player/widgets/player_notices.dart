import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/bulb_loader.dart';
import '../../../app/widgets/error_view.dart';
import '../../../core/network/api_exception.dart';
import '../player_labels.dart';
import '../player_state.dart';
import 'controls_overlay.dart';

// What the player shows over the video beside its controls: the loader,
// "Resuming from", a short note, why it can't play, and Unlock.

/// Loading or reconnecting: the bulbs, and [label] under them.
class PlayerBusy extends StatelessWidget {
  const PlayerBusy({super.key, this.label});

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
            const SizedBox(height: MarqueeSpace.m),
            Text(label, style: MarqueeText.of(context).label),
          ],
        ],
      ),
    );
  }
}

/// "Resuming from 14:32 · Start over", above the seek bar at the start
/// edge. It shows even when the controls are hidden.
class PlayerResumedNote extends StatelessWidget {
  const PlayerResumedNote({
    super.key,
    required this.from,
    required this.onStartOver,
  });

  final Duration from;
  final VoidCallback onStartOver;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final width = MediaQuery.sizeOf(context).width;
    return SafeArea(
      child: Align(
        alignment: AlignmentDirectional.bottomStart,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: ControlsOverlay.gutterFor(width),
            bottom: ControlsOverlay.noteClearance(context),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.palette.booth,
              border: Border.all(color: context.palette.velvet),
              borderRadius: const BorderRadius.all(Radius.circular(999)),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: MarqueeSpace.l),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.playerResumingFrom(formatClock(from)),
                    style: MarqueeText.of(context).label,
                  ),
                  const SizedBox(width: MarqueeSpace.xs),
                  TextButton(
                    onPressed: onStartOver,
                    style: playerButtonStyle(
                      TextButton.styleFrom(
                        foregroundColor: context.palette.bulb,
                        minimumSize: const Size(44, 44),
                      ),
                      PlayerButtonLook.link,
                      palette: context.palette,
                    ),
                    child: Text(l10n.playerStartOver),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A short note above the centre buttons, e.g. "Fill" after the fit chip.
class PlayerToast extends StatelessWidget {
  const PlayerToast({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -0.45),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.booth,
        border: Border.all(color: context.palette.velvet),
        borderRadius: const BorderRadius.all(Radius.circular(999)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: MarqueeSpace.l,
          vertical: MarqueeSpace.s,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: context.palette.cream),
            const SizedBox(width: MarqueeSpace.s),
            Text(label, style: MarqueeText.of(context).label),
          ],
        ),
      ),
    ),
  );
}

/// API errors go through [ErrorView] (it asks the status page once); stream
/// failures say so in the player's own words.
class PlayerFailureView extends StatelessWidget {
  const PlayerFailureView({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onBack,
  });

  final Object? error;
  final VoidCallback onRetry;

  /// A title with no streams: trying again won't help (PLAYER.md §6).
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final error = this.error;
    final unavailable = error == PlayerFailure.unavailable;
    final Widget body = error is ApiException
        ? ErrorView(error: error, onRetry: onRetry)
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                unavailable ? l10n.playerUnavailable : l10n.playerFailed,
                textAlign: TextAlign.center,
                style: MarqueeText.of(context).body
                    .copyWith(color: context.palette.creamSoft),
              ),
              const SizedBox(height: MarqueeSpace.l),
              unavailable
                  ? OutlinedButton(
                      onPressed: onBack,
                      child: Text(
                        MaterialLocalizations.of(context).backButtonTooltip,
                      ),
                    )
                  : OutlinedButton(onPressed: onRetry, child: Text(l10n.retry)),
            ],
          );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(MarqueeSpace.xxl),
          child: body,
        ),
      ),
    );
  }
}

/// While locked: a small Unlock pill at the top end, shown for 3 s after a
/// tap.
class PlayerUnlock extends StatelessWidget {
  const PlayerUnlock({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return SafeArea(
      child: Align(
        alignment: AlignmentDirectional.topEnd,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            top: MarqueeSpace.m,
            end: width >= 600 ? MarqueeSpace.xxxl : MarqueeSpace.l,
          ),
          child: TextButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.lock_open_outlined, size: 20),
            label: Text(AppLocalizations.of(context).playerUnlock),
            style: playerButtonStyle(
              TextButton.styleFrom(
                backgroundColor: context.palette.booth,
                foregroundColor: context.palette.cream,
                side: BorderSide(color: context.palette.velvet),
                shape: const StadiumBorder(),
                minimumSize: const Size(44, 44),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: MarqueeSpace.l,
                ),
              ),
              PlayerButtonLook.chip,
              palette: context.palette,
            ),
          ),
        ),
      ),
    );
  }
}
