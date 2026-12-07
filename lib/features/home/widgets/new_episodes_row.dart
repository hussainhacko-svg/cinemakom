import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/widgets/media_row.dart';
import '../../library/new_episodes_providers.dart';

/// Home's New episodes row (docs/WATCHED.md §4): favorite series that got
/// episodes. A tap opens Details, which clears it. Hidden when empty.
class NewEpisodesRow extends ConsumerWidget {
  const NewEpisodesRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(newEpisodesCheckerProvider);
    final l10n = AppLocalizations.of(context);
    final fresh = ref.watch(newEpisodesProvider);
    return MediaRow(
      title: l10n.rowNewEpisodes,
      items: ref.watch(newEpisodeSeriesProvider),
      noteOf: (item) => newEpisodesNote(l10n, fresh, item.id),
    );
  }
}
