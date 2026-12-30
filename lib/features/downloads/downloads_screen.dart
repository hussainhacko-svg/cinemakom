import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/navigation.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../app/widgets/media_text.dart';
import '../../app/widgets/page_end.dart';
import '../../app/widgets/progress_line.dart';
import '../../app/widgets/reading_width.dart';
import '../../app/widgets/section_header.dart';
import '../../app/widgets/tab_page.dart';
import '../../data/models/download.dart';
import '../../data/repositories/downloads_repository.dart';
import 'background_hint.dart';
import 'download_actions.dart';
import 'download_flow.dart';
import 'download_menu.dart';
import 'play_or_say.dart';
import 'widgets/download_tile.dart';

/// The Downloads tab (DESIGN.md §8, DOWNLOADS.md §5.10): the space used, then
/// **Downloading** (saved progress, speed, time left, pause or resume, cancel)
/// and **On this device** (movies, and each series as one row with its episode
/// count). Everything here plays offline.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(downloadsRepositoryProvider).reconcile());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gutter = MarqueeSpace.pageGutter(MediaQuery.sizeOf(context).width);
    final all = ref.watch(downloadsProvider).value;
    return TabPage(
      title: l10n.navDownloads,
      // The lists are centred on a wide window; the title lines up.
      centeredWidth: MarqueeSpace.readingWidth,
      child: switch (all) {
        null => const SizedBox.shrink(),
        [] => DownloadsEmpty(l10n.downloadsEmpty),
        final all => _Lists(all: all, gutter: gutter),
      },
    );
  }
}

class _Lists extends ConsumerWidget {
  const _Lists({required this.all, required this.gutter});

  final List<Download> all;
  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final active = all.where((d) => d.status.isActive).toList();
    final done = all.where((d) => !d.status.isActive).toList();
    // One row per movie or series, in the order they were last added to.
    final titles = <String, List<Download>>{};
    for (final d in done) {
      (titles[d.titleId] ??= []).add(d);
    }
    // Finished files, and what unfinished ones have saved on disk so far
    // (plus any engine temp files on disk, §5.7).
    final progress =
        ref.watch(downloadProgressProvider).value ??
        const <String, DownloadProgress>{};
    final storage = ref.watch(downloadStorageInfoProvider).value;
    final used = downloadUsedBytes(
      all,
      progress,
      missing: ref.watch(downloadMissingProvider).value ?? const {},
      tempBytes: storage?.tempBytes ?? 0,
    );
    final free = storage?.freeBytes;
    final storageLine = free != null
        ? l10n.downloadsStorageLine(
            context.isolate(formatBytes(l10n, used)),
            context.isolate(formatBytes(l10n, free)),
          )
        : used > 0
        ? l10n.downloadsUsed(context.isolate(formatBytes(l10n, used)))
        : null;
    return ReadingWidth(
      gutter: gutter,
      centered: true,
      builder: (context, insets) => ListView(
        padding: insets.copyWith(bottom: pageEndSpace(context)),
        children: [
          if (storageLine != null) Text(storageLine, style: text.caption),
          if (ref.watch(backgroundHintProvider)) const _BackgroundHint(),
          if (active.isNotEmpty) ...[
            const SizedBox(height: MarqueeSpace.l),
            SectionHeader(title: l10n.downloadsDownloading),
            const SizedBox(height: MarqueeSpace.s),
            for (final d in active) _ActiveRow(download: d),
          ],
          if (titles.isNotEmpty) ...[
            const SizedBox(height: MarqueeSpace.l),
            SectionHeader(title: l10n.downloadsOnDevice),
            const SizedBox(height: MarqueeSpace.s),
            for (final group in titles.values) _TitleRow(downloads: group),
          ],
        ],
      ),
    );
  }
}

/// Why a download waited for the app to be opened, and what allows it to go
/// on by itself (docs/DOWNLOADS.md §13.44).
class _BackgroundHint extends ConsumerWidget {
  const _BackgroundHint();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final hint = ref.read(backgroundHintProvider.notifier);
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: MarqueeSpace.m),
      child: Material(
        color: context.palette.booth,
        borderRadius: const BorderRadius.all(MarqueeRadius.card),
        child: Padding(
          padding: const EdgeInsets.all(MarqueeSpace.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.backgroundHintText,
                style: MarqueeText.of(context).body,
              ),
              const SizedBox(height: MarqueeSpace.m),
              // Wraps at large text sizes
              Wrap(
                spacing: MarqueeSpace.s,
                runSpacing: MarqueeSpace.s,
                children: [
                  FilledButton(
                    onPressed: () => unawaited(hint.openAppInfo()),
                    child: Text(l10n.backgroundHintOpen),
                  ),
                  TextButton(
                    onPressed: () => unawaited(hint.dismiss()),
                    child: Text(l10n.backgroundHintDismiss),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _where(AppLocalizations l10n, Download d) => d.isEpisode
    ? '${l10n.seasonNumber(d.season!)} · ${episodeLabel(l10n, d.asEpisode!.numbering)}'
    : '';

class _ActiveRow extends ConsumerWidget {
  const _ActiveRow({required this.download});

  final Download download;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final d = download;
    final progress = ref.watch(progressOfProvider(d.videoId));
    final repo = ref.read(downloadsRepositoryProvider);
    final fraction = downloadFraction(d, progress);
    final sizes = downloadSizesLabel(l10n, d, progress);
    final retry = d.status == DownloadStatus.failed
        ? watchRetryKind(ref, d)
        : null;
    // Two caption lines: state + saved bytes, then live speed and time left.
    final status = switch (d.status) {
      DownloadStatus.running => context.joinMeta([
        if (d.startedOver) l10n.downloadStartedOver,
        ?sizes,
        if (sizes == null && !d.startedOver) l10n.downloadingStatus,
      ]),
      DownloadStatus.queued => context.joinMeta([
        if (d.startedOver) l10n.downloadStartedOver else l10n.downloadQueued,
        ?sizes,
      ]),
      DownloadStatus.paused => context.joinMeta([
        d.isWaitingForConnection
            ? l10n.downloadWaitingConnection
            : l10n.downloadPaused,
        ?sizes,
      ]),
      DownloadStatus.failed => context.joinMeta([
        downloadProblemText(l10n, d),
        // Its saved bytes can't be used: say so before Start over
        if (retry == RetryKind.startOver) l10n.downloadCantContinue else ?sizes,
      ]),
      DownloadStatus.checking =>
        progress == null
            ? l10n.downloadChecking
            : context.joinMeta(checkingParts(l10n, progress)),
      DownloadStatus.complete => '',
    };
    final pace = d.status == DownloadStatus.running
        ? context.joinMeta([
            if (progress?.bytesPerSecond case final speed? when speed > 0)
              l10n.downloadSpeed(formatBytes(l10n, speed.round())),
            if (progress?.timeLeft case final left? when left > Duration.zero)
              minutesLeft(l10n, left),
          ])
        : '';
    final where = _where(l10n, d);
    final running =
        d.status == DownloadStatus.running || d.status == DownloadStatus.queued;
    return DownloadTile(
      posterUrl: d.posterUrl,
      onMenu: () => showDownloadMenu(context, ref, d),
      menu: () => downloadContextMenu(context, ref, d),
      trailing: [
        // Downloaded and being checked: nothing to pause or resume.
        if (d.status != DownloadStatus.checking)
          IconButton(
            tooltip: running
                ? l10n.downloadPause
                : retry != null
                ? retryLabel(l10n, retry)
                : l10n.downloadResume,
            onPressed: () => running
                ? repo.pause(d.videoId)
                : resumeDownload(context, ref, d),
            icon: Icon(
              running
                  ? Icons.pause_rounded
                  : switch (retry) {
                      // Download again fetches it from 0: not a retry (§2, 18)
                      RetryKind.downloadAgain => Icons.download_rounded,
                      RetryKind.startOver => Icons.restart_alt_rounded,
                      RetryKind.tryAgain => Icons.refresh_rounded,
                      // Continues from its bytes, like Resume
                      RetryKind.continueSaved ||
                      null => Icons.play_arrow_rounded,
                    },
              size: 22,
            ),
          ),
        IconButton(
          tooltip: l10n.downloadCancel,
          onPressed: () => confirmCancel(context, ref, d),
          icon: const Icon(Icons.close_rounded, size: 22),
        ),
      ],
      children: [
        Text(
          context.titleOf(d.item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.label,
        ),
        if (where.isNotEmpty)
          Text(
            where,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.caption,
          ),
        const SizedBox(height: MarqueeSpace.s),
        // Full width, showing saved progress in every state (dimmed when idle).
        SizedBox(
          width: double.infinity,
          child: ProgressLine(
            value: fraction,
            track: context.palette.velvetStrong,
            color:
                d.status == DownloadStatus.running ||
                    d.status == DownloadStatus.checking
                ? context.palette.bulb
                : context.palette.dust,
          ),
        ),
        const SizedBox(height: MarqueeSpace.xs),
        // These wrap: cut, a failed row didn't say why, and large text lost
        // the sizes
        Text(
          status,
          style: d.status == DownloadStatus.failed
              ? text.caption.copyWith(color: context.palette.ember)
              : text.caption,
        ),
        if (pace.isNotEmpty) Text(pace, style: text.caption),
      ],
    );
  }
}

/// A finished movie (plays on tap), or a series (opens its episodes).
class _TitleRow extends ConsumerWidget {
  const _TitleRow({required this.downloads});

  final List<Download> downloads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final first = downloads.first;
    final bytes = first.totalBytes ?? 0;
    final series = first.isEpisode;
    final missingMovie =
        !series && ref.watch(isDownloadMissingProvider(first.videoId));
    final meta = missingMovie
        ? l10n.downloadFileRemoved
        : series
        ? downloadsSummary(context, downloads)
        : context.joinMeta([
            first.quality,
            if (bytes > 0) formatBytes(l10n, bytes),
          ]);
    return DownloadTile(
      posterUrl: first.posterUrl,
      onTap: () => series
          ? openSavedSeries(context, first.titleId)
          : missingMovie
          ? showDownloadMenu(context, ref, first)
          : playOrSay(context, ref, first.request),
      onMenu: series
          ? () => showSavedSeriesMenu(context, ref, first)
          : () => showDownloadMenu(context, ref, first),
      menu: series
          ? () => savedSeriesMenu(context, ref, first)
          : () => downloadContextMenu(context, ref, first),
      trailing: [
        if (series)
          Padding(
            padding: EdgeInsetsDirectional.only(end: MarqueeSpace.s),
            // Mirrors in RTL (the icon matches the text direction).
            child: Icon(
              Icons.chevron_right_rounded,
              color: context.palette.dust,
            ),
          )
        else if (missingMovie)
          IconButton(
            tooltip: l10n.downloadAgain,
            onPressed: () => redownloadMissing(context, ref, first),
            icon: Icon(
              Icons.refresh_rounded,
              size: 22,
              color: context.palette.ember,
            ),
          )
        else
          IconButton(
            tooltip: l10n.play,
            onPressed: () => playOrSay(context, ref, first.request),
            icon: Icon(
              Icons.play_arrow_rounded,
              size: 22,
              color: context.palette.bulb,
            ),
          ),
      ],
      children: [
        Text(
          context.titleOf(first.item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.label,
        ),
        const SizedBox(height: 2),
        Text(
          meta,
          style: missingMovie
              ? text.caption.copyWith(color: context.palette.ember)
              : text.caption,
        ),
      ],
    );
  }
}
