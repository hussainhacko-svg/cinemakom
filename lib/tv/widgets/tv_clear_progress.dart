import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/widgets/media_text.dart';
import '../../data/models/watch_progress.dart';
import '../../data/repositories/library_repository.dart';
import '../focus/tv_focusable.dart';
import '../theme/tv_space.dart';
import 'tv_downloads.dart';
import 'tv_focus_look.dart';

/// What Clear progress looks like on TV, with or without its name beside it.
const tvClearProgressIcon = Icons.restart_alt_rounded;

/// Forgets how far [what] ("Episode 6", a movie's title) was watched. It asks
/// first, opened on the safe answer: the TV has no message with Undo, as the
/// phone does (docs/TV.md §7.3).
Future<void> tvClearProgress(
  BuildContext context,
  WidgetRef ref,
  WatchProgress p, {
  required String what,
}) async {
  final l10n = AppLocalizations.of(context);
  final library = ref.read(libraryRepositoryProvider);
  final sure = await tvConfirm(
    context,
    l10n.clearProgress,
    [
      context.joinMeta([
        what,
        p.isFinished ? l10n.episodeWatched : minutesLeft(l10n, p.remaining),
      ]),
      l10n.tvClearProgressQuestion,
    ].join('\n'),
    l10n.keepIt,
  );
  if (sure) await library.clearProgress(p.videoId);
}

/// An episode's Clear progress cell, item [index]: a round button the size
/// of its download button, on the episodes watched, even partly.
class TvEpisodeClearButton extends StatelessWidget {
  const TvEpisodeClearButton({
    super.key,
    required this.index,
    required this.what,
    required this.onSelect,
  });

  final int index;

  /// The episode ("Episode 6").
  final String what;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => TvFocusable(
    index: index,
    label: '${AppLocalizations.of(context).clearProgress}, $what',
    onSelect: onSelect,
    builder: (context, focused) => TvRing(
      on: focused,
      radius: TvRing.pill,
      gap: TvFocusStyle.buttonGap,
      child: Container(
        width: TvEpisodeDownloadButton.size,
        height: TvEpisodeDownloadButton.size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: focused ? context.palette.boothRaised : context.palette.booth,
          border: Border.all(color: context.palette.velvet),
        ),
        child: Icon(
          tvClearProgressIcon,
          size: 22,
          color: context.palette.cream,
        ),
      ),
    ),
  );
}
