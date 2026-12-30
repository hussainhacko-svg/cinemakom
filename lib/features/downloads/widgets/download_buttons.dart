import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/widgets/media_text.dart';
import '../../../data/models/download.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/playback_models.dart';
import '../download_actions.dart';
import '../download_flow.dart';
import '../download_menu.dart';

/// Details' Download button for a movie (DESIGN.md §8 secondary pill):
/// "Download", then its progress, then "Downloaded". A started one opens
/// [showDownloadMenu].
class DownloadPill extends ConsumerWidget {
  const DownloadPill({super.key, required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(downloadOfProvider(item.id));
    final progress = ref.watch(progressOfProvider(item.id));
    final missing = ref.watch(isDownloadMissingProvider(item.id));
    return OutlinedButton.icon(
      onPressed: () => d == null
          ? startDownload(context, ref, item)
          : showDownloadMenu(context, ref, d),
      icon: downloadIcon(d, progress, size: 18, missing: missing),
      label: Text(downloadStateLabel(context, d, progress, missing: missing)),
    );
  }
}

/// An episode row's download button (40 px): the state's icon; a tap
/// downloads, or opens [showDownloadMenu].
class EpisodeDownloadButton extends ConsumerWidget {
  const EpisodeDownloadButton({
    super.key,
    required this.series,
    required this.episode,
  });

  final MediaItem series;
  final Episode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final d = ref.watch(downloadOfProvider(episode.id));
    final progress = ref.watch(progressOfProvider(episode.id));
    final missing = ref.watch(isDownloadMissingProvider(episode.id));
    return IconButton(
      tooltip: d == null
          ? l10n.downloadEpisode
          : d.status == DownloadStatus.complete
          ? (missing ? l10n.downloadFileRemoved : l10n.downloaded)
          : d.status == DownloadStatus.failed
          ? downloadProblemText(l10n, d)
          : d.status == DownloadStatus.checking
          ? l10n.downloadChecking
          : l10n.downloadingStatus,
      onPressed: () => d == null
          ? startDownload(context, ref, series, episode: episode)
          : showDownloadMenu(context, ref, d),
      style: IconButton.styleFrom(fixedSize: const Size.square(40)),
      icon: downloadIcon(d, progress, missing: missing),
    );
  }
}

/// Details' "Download season" (a secondary pill above the episode rows).
class SeasonDownloadButton extends ConsumerWidget {
  const SeasonDownloadButton({
    super.key,
    required this.series,
    required this.season,
  });

  final MediaItem series;
  final List<Episode> season;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OutlinedButton.icon(
    onPressed: () => startSeasonDownload(context, ref, series, season),
    icon: const Icon(Icons.download_rounded, size: 18),
    label: Text(AppLocalizations.of(context).downloadSeason),
  );
}

/// What a movie's download is doing, in a few words: "Download", then its
/// progress, then "Downloaded" (Details' pill and the right-click menu).
String downloadStateLabel(
  BuildContext context,
  Download? d,
  DownloadProgress? progress, {
  bool missing = false,
}) {
  final l10n = AppLocalizations.of(context);
  return switch (d?.status) {
    null => l10n.download,
    DownloadStatus.complete when missing => l10n.downloadFileRemoved,
    DownloadStatus.complete => l10n.downloaded,
    DownloadStatus.paused =>
      d!.isWaitingForConnection
          ? l10n.downloadWaitingConnection
          : l10n.downloadPaused,
    DownloadStatus.failed => downloadProblemText(l10n, d!),
    DownloadStatus.queued => l10n.downloadQueued,
    DownloadStatus.checking =>
      progress == null
          ? l10n.downloadChecking
          : context.joinMeta(checkingParts(l10n, progress)),
    DownloadStatus.running =>
      progress == null && d!.downloadedBytes == 0
          ? l10n.downloadingStatus
          : context.joinMeta([
              l10n.downloadingStatus,
              '${(downloadFraction(d!, progress) * 100).floor()}%',
            ]),
  };
}

/// The icon a download shows in its state.
Widget downloadIcon(
  Download? d,
  DownloadProgress? progress, {
  double size = 20,
  bool missing = false,
}) => switch (d?.status) {
  null => Icon(Icons.download_rounded, size: size),
  DownloadStatus.complete when missing => Builder(
    builder: (context) => Icon(
      Icons.error_outline_rounded,
      size: size,
      color: context.palette.ember,
    ),
  ),
  DownloadStatus.complete => Builder(
    builder: (context) => Icon(
      Icons.download_done_rounded,
      size: size,
      color: context.palette.bulb,
    ),
  ),
  DownloadStatus.failed => Builder(
    builder: (context) => Icon(
      Icons.error_outline_rounded,
      size: size,
      color: context.palette.ember,
    ),
  ),
  DownloadStatus.paused => Icon(Icons.pause_rounded, size: size),
  DownloadStatus.checking => DownloadRing(
    fraction: 1,
    size: size + 2,
    child: Icon(Icons.hourglass_top_rounded, size: size * 0.6),
  ),
  DownloadStatus.queued || DownloadStatus.running => DownloadRing(
    fraction: downloadFraction(d!, progress),
    size: size + 2,
    child: Icon(Icons.arrow_downward_rounded, size: size * 0.6),
  ),
};

/// A determinate ring for a running download (not a loading spinner:
/// DESIGN.md §4 keeps those out), with [child] in the middle.
class DownloadRing extends StatelessWidget {
  const DownloadRing({
    super.key,
    required this.fraction,
    required this.child,
    this.size = 22,
  });

  final double fraction;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: CircularProgressIndicator(
            value: fraction.clamp(0.02, 1),
            strokeWidth: 2,
            color: context.palette.bulb,
            backgroundColor: context.palette.velvet,
          ),
        ),
        child,
      ],
    ),
  );
}
