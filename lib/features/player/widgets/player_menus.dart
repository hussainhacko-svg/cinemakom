import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../data/models/playback_models.dart';
import '../player_labels.dart';
import '../player_state.dart';
import '../quality.dart';
import 'chip_menus.dart';

/// The chips' menus. On narrow screens [MoreMenu] lists them.
enum ChipMenu { subtitles, quality, speed, fit }

/// The qualities this video has; picks a [VideoSource].
class QualityMenu extends StatelessWidget {
  const QualityMenu({super.key, required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ChoiceMenu<VideoSource>(
      title: l10n.playerQuality,
      selected: state.quality,
      choices: [
        for (final s in state.sources)
          MenuChoice(
            s,
            s.label,
            caption: s.height == 2160 ? l10n.quality4kCaption : null,
          ),
      ],
    );
  }
}

/// [playerSpeeds]; picks one.
class SpeedMenu extends StatelessWidget {
  const SpeedMenu({super.key, required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) => ChoiceMenu<double>(
    title: AppLocalizations.of(context).playerSpeed,
    selected: state.speed,
    choices: [for (final s in playerSpeeds) MenuChoice(s, speedLabel(s))],
  );
}

/// Fit, Fill and Stretch; picks a [VideoFit].
class FitMenu extends StatelessWidget {
  const FitMenu({super.key, required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ChoiceMenu<VideoFit>(
      title: l10n.playerScreenFit,
      selected: state.fit,
      choices: [
        for (final f in VideoFit.values) MenuChoice(f, fitLabel(l10n, f)),
      ],
    );
  }
}

/// Narrow screens: one menu with each chip and its value; picks the
/// [ChipMenu] to open.
class MoreMenu extends StatelessWidget {
  const MoreMenu({super.key, required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final quality = state.quality;
    return ChoiceMenu<ChipMenu>(
      title: l10n.playerMore,
      choices: [
        if (state.subtitles.length > 1)
          MenuChoice(
            ChipMenu.subtitles,
            l10n.playerSubtitles,
            trailing: subtitleLabel(l10n, state.subtitle),
          ),
        if (quality != null && state.sources.length > 1)
          MenuChoice(
            ChipMenu.quality,
            l10n.playerQuality,
            trailing: qualityChipLabel(quality),
          ),
        MenuChoice(
          ChipMenu.speed,
          l10n.playerSpeed,
          trailing: speedLabel(state.speed),
        ),
        MenuChoice(
          ChipMenu.fit,
          l10n.playerScreenFit,
          trailing: fitLabel(l10n, state.fit),
        ),
      ],
    );
  }
}
