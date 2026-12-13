import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/widgets/row_scroller.dart';
import '../../../app/widgets/section_header.dart';
import '../../downloads/download_flow.dart';
import '../../library/library_providers.dart';
import '../../library/widgets/continue_card.dart';

/// Home's Continue watching row (DESIGN.md §5 continue cards): the same
/// list as the Library's ([continueEntriesProvider]). A tap plays where it
/// was left, or the next episode. Hidden when empty.
class ContinueRow extends ConsumerWidget {
  const ContinueRow({super.key, this.downloadedFirst = false});

  /// The ones that play without Cinemana come first (Offline Home).
  final bool downloadedFirst;

  static const _cardWidth = 300.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var items =
        ref.watch(continueEntriesProvider).value ?? const <ContinueEntry>[];
    if (items.isEmpty) return const SizedBox.shrink();
    if (downloadedFirst) {
      final saved = {
        for (final e in items)
          if (ref.watch(isDownloadedProvider(e.videoId))) e,
      };
      items = [...saved, ...items.where((e) => !saved.contains(e))];
    }
    final gutter = MarqueeSpace.gutter(MediaQuery.sizeOf(context).width);
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: MarqueeSpace.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: gutter,
              end: gutter - MarqueeSpace.s,
              bottom: MarqueeSpace.s,
            ),
            child: SectionHeader(
              title: AppLocalizations.of(context).rowContinueWatching,
            ),
          ),
          SizedBox(
            height: ContinueCard.heightFor(MediaQuery.textScalerOf(context)),
            child: DesktopRowScroller(
              itemExtent: _cardWidth,
              spacing: MarqueeSpace.m,
              padding: gutter,
              builder: (context, controller) => ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsetsDirectional.symmetric(horizontal: gutter),
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MarqueeSpace.m),
                itemBuilder: (_, i) => SizedBox(
                  width: _cardWidth,
                  child: ContinueCard(entry: items[i]),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
