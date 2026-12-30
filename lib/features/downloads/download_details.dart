import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/theme/marquee_text.dart';
import '../../core/platform/platform_info.dart';
import '../../data/models/download.dart';
import '../../data/repositories/downloads_repository.dart';
import 'download_actions.dart';
import 'download_flow.dart';

/// Shows a download's reason, engine message, quality, size (or saved
/// progress while unfinished) and file path (docs/DOWNLOADS.md §5.10).
Future<void> showDownloadDetails(
  BuildContext context,
  WidgetRef ref,
  Download d,
) async {
  final l10n = AppLocalizations.of(context);
  final text = MarqueeText.of(context);
  final repo = ref.read(downloadsRepositoryProvider);
  final progress = ref.read(progressOfProvider(d.videoId));
  final path = await repo.filePath(d);
  if (!context.mounted) return;
  final sizes = downloadDetailSize(l10n, d, progress);
  final finished = d.status == DownloadStatus.complete;
  final missing = ref.read(isDownloadMissingProvider(d.videoId));
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: context.palette.booth,
      title: Text(l10n.downloadDetails, style: text.title),
      // Long engine messages and paths scroll rather than overflow.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (d.status == DownloadStatus.failed) ...[
              Text(l10n.downloadDetailReason, style: text.caption),
              const SizedBox(height: 2),
              Text(
                downloadProblemText(l10n, d),
                style: text.body.copyWith(color: context.palette.ember),
              ),
              const SizedBox(height: MarqueeSpace.m),
            ],
            if (d.problemDetail case final detail? when detail.isNotEmpty) ...[
              Text(l10n.downloadDetailEngine, style: text.caption),
              const SizedBox(height: 2),
              Text(detail, style: text.caption),
              const SizedBox(height: MarqueeSpace.m),
            ],
            Text(l10n.downloadDetailQuality, style: text.caption),
            const SizedBox(height: 2),
            Text(d.quality, style: text.body),
            const SizedBox(height: MarqueeSpace.m),
            if (sizes != null) ...[
              Text(
                finished
                    ? l10n.downloadDetailSize
                    : l10n.downloadDetailProgress,
                style: text.caption,
              ),
              const SizedBox(height: 2),
              Text(sizes, style: text.body),
              const SizedBox(height: MarqueeSpace.m),
            ],
            Text(l10n.downloadDetailPath, style: text.caption),
            const SizedBox(height: 2),
            // A path reads left to right in Arabic too: in RTL its leading
            // "/" moved to the end.
            SelectableText(
              path,
              textDirection: TextDirection.ltr,
              style: text.caption,
            ),
          ],
        ),
      ),
      actions: [
        if (isDesktop && finished && !missing)
          TextButton(
            onPressed: () => showInFolder(path),
            child: Text(l10n.downloadShowInFolder),
          ),
        if (isTouchMobile && finished && !missing)
          TextButton(
            onPressed: () => openDownloadWith(context, ref, d),
            child: Text(l10n.downloadOpenWith),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.downloadClose),
        ),
      ],
    ),
  );
}
