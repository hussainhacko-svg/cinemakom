import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/media_text.dart';
import '../../../app/widgets/section_header.dart';
import '../../../data/models/media_details.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/playback_models.dart';
import '../details_providers.dart';

/// How many names a fact lists: the first ones the server sends, which are
/// the billed ones. Cast and crew below has everyone.
const _starring = 4;
const _writers = 3;

/// The facts beside a wide details header (DESIGN.md §8): original title,
/// directors, writers, the first actors, audio and subtitle languages, and
/// the length (a series: its seasons). A fact the title doesn't have is
/// left out; with none, so is the panel's body. A `booth` card.
class AboutPanel extends ConsumerWidget {
  const AboutPanel({
    super.key,
    required this.item,
    required this.details,
    this.unloaded = false,
  });

  final MediaItem item;

  /// `null` while the full record loads: the panel shows what [item] has.
  final MediaDetails? details;

  /// The record couldn't be loaded: without a fact, no panel.
  final bool unloaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final arabic = context.isArabicUi;
    final details = this.details;

    String names(Iterable<StaffCredit> credits, int most) => credits
        .take(most)
        .map((c) => context.isolate(c.name))
        .join(l10n.factListSeparator);

    final title = context.titleOf(item);
    final original = item.otherTitle?.trim();
    final seasons = item.isSeries
        ? (ref.watch(episodesProvider(item.seriesId)).value ??
                  const <Episode>[])
              .map((e) => e.season)
              .toSet()
              .length
        : 0;

    final facts = <(String, String)>[
      if (original != null &&
          original.isNotEmpty &&
          original.toLowerCase() != title.toLowerCase())
        (l10n.factOriginalTitle, context.isolate(original)),
      if (details != null && details.directors.isNotEmpty)
        (l10n.factDirectedBy, names(details.directors, 1 << 20)),
      if (details != null && details.writers.isNotEmpty)
        (l10n.factWrittenBy, names(details.writers, _writers)),
      if (details != null && details.actors.isNotEmpty)
        (l10n.factStarring, names(details.actors, _starring)),
      if (details != null && details.audioLanguages.isNotEmpty)
        (
          l10n.factAudio,
          [for (final l in details.audioLanguages) ?l.resolve(arabic: arabic)]
              .join(l10n.factListSeparator),
        ),
      if (details != null && _subtitles(l10n, details.subtitles).isNotEmpty)
        (l10n.factSubtitles, _subtitles(l10n, details.subtitles)),
      if (!item.isSeries && item.duration != null)
        (l10n.factLength, formatDuration(l10n, item.duration!))
      else if (seasons > 0)
        (l10n.factLength, l10n.seasonCount(seasons)),
    ];

    if (unloaded && facts.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.booth,
        borderRadius: const BorderRadius.all(MarqueeRadius.panel),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          MarqueeSpace.xxl,
          MarqueeSpace.xl,
          MarqueeSpace.xxl,
          MarqueeSpace.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(title: l10n.aboutTitle),
            for (final (label, value) in facts) ...[
              const SizedBox(height: MarqueeSpace.l),
              _Fact(label: label, value: value),
            ],
          ],
        ),
      ),
    );
  }

  /// "Arabic, English": each language once, in the server's order (the
  /// styled track is Arabic too).
  static String _subtitles(AppLocalizations l10n, List<SubtitleTrack> tracks) {
    final seen = <String>{};
    for (final t in tracks) {
      seen.add(t.isStyled ? 'ar' : t.languageCode.toLowerCase());
    }
    return [
      for (final code in seen)
        switch (code) {
          'ar' => l10n.subtitleArabic,
          'en' => l10n.subtitleEnglish,
          _ => code.toUpperCase(),
        },
    ].join(l10n.factListSeparator);
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeText.of(context);
    final arabicLabel = MarqueeText.hasArabic(label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(arabicLabel ? label : label.toUpperCase(), style: text.factLabel),
        const SizedBox(height: MarqueeSpace.xs),
        Text(
          value,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: text.body.copyWith(color: context.palette.cream),
        ),
      ],
    );
  }
}
