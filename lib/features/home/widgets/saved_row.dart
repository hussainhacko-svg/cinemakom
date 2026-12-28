import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/navigation.dart';
import '../../../app/widgets/media_row.dart';
import '../../../app/widgets/poster_card.dart';
import '../../downloads/download_actions.dart';
import '../../downloads/download_flow.dart';
import '../../downloads/play_or_say.dart';

/// "On this device": what still plays without Cinemana (docs/OFFLINE.md
/// §4.5). A movie plays; a series opens its downloaded episodes. See all is
/// the Downloads tab. The menus are the ones of the Downloads tab.
class SavedRow extends ConsumerWidget {
  const SavedRow({super.key, required this.titles});

  final List<SavedTitle> titles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return MediaRow(
      title: l10n.downloadsOnDevice,
      items: [for (final t in titles) t.first.item],
      onSeeAll: () => showDownloadsTab(context),
      card: (_, i) {
        final title = titles[i];
        final d = title.first;
        return PosterCard(
          key: ValueKey(d.titleId),
          item: d.item,
          meta: title.isSeries
              ? l10n.downloadEpisodeCount(title.downloads.length)
              : d.quality,
          onTap: () => title.isSeries
              ? openSavedSeries(context, d.titleId)
              : playOrSay(context, ref, d.request),
          onLongPress: () => title.isSeries
              ? showSavedSeriesMenu(context, ref, d)
              : showDownloadMenu(context, ref, d),
          menu: () => title.isSeries
              ? savedSeriesMenu(context, ref, d)
              : downloadContextMenu(context, ref, d),
        );
      },
    );
  }
}
