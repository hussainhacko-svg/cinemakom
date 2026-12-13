import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/bulb_loader.dart';
import '../../../app/widgets/error_view.dart';
import '../../../core/network/api_exception.dart';
import '../offline_notice_flow.dart';

/// The top of the Offline Home (docs/OFFLINE.md §4.5), where the hero goes:
/// why Cinemana can't be reached, that the downloads still play, and Try
/// again. Once it's back, the loader, until the hero takes its place.
class OfflineNotice extends ConsumerStatefulWidget {
  const OfflineNotice({super.key, this.hasDownloads = false});

  final bool hasDownloads;

  @override
  ConsumerState<OfflineNotice> createState() => _OfflineNoticeState();
}

class _OfflineNoticeState extends ConsumerState<OfflineNotice>
    with OfflineNoticeFlow {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final why = watchWhy(l10n);
    final gutter = MarqueeSpace.gutter(MediaQuery.sizeOf(context).width);
    final line = text.body.copyWith(color: context.palette.creamSoft);
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: gutter,
        vertical: MarqueeSpace.xxl,
      ),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          // Keeps its room, so the rows under it stay where they are.
          Visibility(
            visible: why.away,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: ErrorView(
              error: const ApiException(ApiErrorKind.unreachable),
              busy: trying,
              onRetry: tryNow,
              message: Semantics(
                liveRegion: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: MarqueeSpace.measure,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text.arabic ? why.title : why.title.toUpperCase(),
                        style: text.displayLarge,
                      ),
                      const SizedBox(height: MarqueeSpace.s),
                      if (why.text case final more?) Text(more, style: line),
                      if (widget.hasDownloads)
                        Text(l10n.offlineDownloadsPlay, style: line),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!why.away) const BulbLoader(),
        ],
      ),
    );
  }
}
