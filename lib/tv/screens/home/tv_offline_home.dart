import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../features/downloads/download_flow.dart';
import '../../../features/home/offline_notice_flow.dart';
import '../../focus/tv_zone.dart';
import '../../theme/tv_text.dart';
import '../../tv_navigation.dart';
import '../../widgets/tv_button.dart';
import '../../widgets/tv_poster_card.dart';
import '../../widgets/tv_row.dart';
import 'tv_home_hero.dart';

/// The top of the Offline Home (docs/OFFLINE.md §4.5), in the hero's room:
/// why Cinemana can't be reached, that the downloads still play, and Try
/// again, zone [order]. Once it's back the button shows the loader, and
/// keeps the focus if it has it, until the hero takes its place.
class TvOfflineNotice extends ConsumerStatefulWidget {
  const TvOfflineNotice({
    super.key,
    required this.order,
    required this.hasDownloads,
  });

  final int order;

  /// `null` until it's known. Without any, focus starts on Try again.
  final bool? hasDownloads;

  @override
  ConsumerState<TvOfflineNotice> createState() => _TvOfflineNoticeState();
}

class _TvOfflineNoticeState extends ConsumerState<TvOfflineNotice>
    with OfflineNoticeFlow {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final why = watchWhy(l10n);
    final line = text.body.copyWith(color: context.palette.creamSoft);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TvHomeHero.height),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Keeps its room, so the button and the rows stay where they are.
          Visibility(
            visible: why.away,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text.arabic ? why.title : why.title.toUpperCase(),
                    style: text.displayLarge,
                  ),
                  const SizedBox(height: 8),
                  if (why.text case final more?) Text(more, style: line),
                  if (widget.hasDownloads ?? false)
                    Text(l10n.offlineDownloadsPlay, style: line),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          TvZone.row(
            order: widget.order,
            initial: widget.hasDownloads == false,
            keyline: 0,
            child: TvButton(
              index: 0,
              label: l10n.retry,
              busy: trying || !why.away,
              onSelect: tryNow,
            ),
          ),
        ],
      ),
    );
  }
}

/// "On this device": what still plays without Cinemana, zone [order]. A
/// movie plays; a series opens its downloaded episodes. See all is the
/// Downloads tab, where each can be deleted.
class TvSavedRow extends StatelessWidget {
  const TvSavedRow({
    super.key,
    required this.order,
    required this.titles,
    required this.initial,
  });

  final int order;
  final List<SavedTitle> titles;

  /// Home's focus starts here (R11): on the first one.
  final bool initial;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TvPosterRow(
      order: order,
      initial: initial,
      withTop: true,
      title: l10n.downloadsOnDevice,
      items: [for (final t in titles) t.first.item],
      onSeeAll: () => context.go('/downloads'),
      card: (i) {
        final title = titles[i];
        final d = title.first;
        return TvPosterCard(
          index: i,
          item: d.item,
          size: TvPosterSize.row,
          meta: title.isSeries
              ? l10n.downloadEpisodeCount(title.downloads.length)
              : d.quality,
          onSelect: () => title.isSeries
              ? tvOpenSavedSeries(context, d.titleId)
              : tvOpenPlayer(context, d.request),
        );
      },
    );
  }
}
