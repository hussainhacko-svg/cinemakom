import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/media_image.dart';
import '../../../app/widgets/media_text.dart';
import '../../../app/widgets/pressable.dart';
import '../../../data/models/media_details.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/library_repository.dart';
import '../../downloads/play_or_say.dart';
import '../../downloads/widgets/download_buttons.dart';
import '../../library/clear_progress.dart';
import '../../library/widgets/favorite_button.dart';
import '../../library/widgets/watched_button.dart';
import '../details_providers.dart';
import '../play_target.dart';
import 'about_panel.dart';
import 'copy_text.dart';
import 'genre_chips.dart';
import 'poster_viewer.dart';

/// From this content width the details header puts the text beside a large
/// poster (the desktop two-column layout).
const _wideHeader = 900.0;

/// From this content width the header grows a size (a larger poster, title
/// and synopsis) and an About panel takes the end of the row (DESIGN.md §8).
/// A 1280 dp window is just past it; the page stops growing at
/// `MarqueeSpace.pageWidth`.
const _cinemaHeader = 1150.0;

class DetailsHeader extends ConsumerWidget {
  const DetailsHeader({
    super.key,
    required this.item,
    required this.details,
    required this.gutter,
    required this.unloaded,
  });

  final MediaItem item;
  final MediaDetails? details;
  final double gutter;

  /// [details] couldn't be loaded.
  final bool unloaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final arabic = context.isArabicUi;
    final title = context.titleOf(item);
    final arabicTitle = MarqueeText.hasArabic(title);
    final details = this.details;

    final meta = [
      if (item.year != null) '${item.year}',
      ...item.categories.take(3).map((c) => c.resolve(arabic: arabic) ?? ''),
      if (!item.isSeries && item.duration != null)
        formatDuration(l10n, item.duration!),
    ].where((s) => s.isNotEmpty).join(' · ');
    final audio = [
      for (final l in details?.audioLanguages ?? const [])
        ?l.resolve(arabic: arabic),
    ].join(', ');
    final external = details?.imdbUrl;
    final trailer = details?.trailerUrl;
    // A movie that was watched, even partly. An episode has Clear progress
    // in its row's menu.
    final watched = item.isSeries
        ? null
        : ref.watch(watchProgressProvider(item.id)).value;

    // [cinema]: the wide header's larger sizes, with audio in the About
    // panel instead.
    List<Widget> titleBlock({required bool cinema}) => [
      CopyTitle(
        title,
        shown: arabicTitle ? title : title.toUpperCase(),
        style: cinema
            ? text.displayWideFor(title)
            : text.displayLargeFor(title),
      ),
      if (meta.isNotEmpty) ...[
        SizedBox(height: cinema ? MarqueeSpace.m : MarqueeSpace.s),
        Text(meta, style: cinema ? text.captionLarge : text.caption),
      ],
      if (audio.isNotEmpty && !cinema) ...[
        const SizedBox(height: 2),
        Text(l10n.audioLanguages(audio), style: text.caption),
      ],
      if (external != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => _open(external),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 36),
            ),
            // Anime links go to MyAnimeList (PLAN.md §4.1).
            child: Text(details!.imdbUrlIsImdb ? 'IMDb' : 'MyAnimeList'),
          ),
        ),
    ];

    final actions = Wrap(
      spacing: MarqueeSpace.m,
      runSpacing: MarqueeSpace.m,
      children: [
        _PlayButton(item: item),
        FavoritePill(item: item),
        if (!item.isSeries) DownloadPill(item: item),
        if (!item.isSeries) WatchedPill(item: item),
        if (trailer != null)
          OutlinedButton.icon(
            onPressed: () => _open(trailer),
            icon: const Icon(Icons.smart_display_outlined, size: 18),
            label: Text(l10n.trailer),
          ),
        // Last, so it moves none of the others when it comes and goes.
        if (watched != null)
          OutlinedButton.icon(
            onPressed: () => clearProgress(context, ref, watched),
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: Text(l10n.clearProgress),
          ),
      ],
    );

    final description = item.description.resolve(arabic: arabic);
    List<Widget> extras({required bool cinema}) => [
      SizedBox(height: cinema ? MarqueeSpace.xxl : MarqueeSpace.l),
      actions,
      if (description != null && description.isNotEmpty) ...[
        SizedBox(height: cinema ? MarqueeSpace.xxl : MarqueeSpace.l),
        // About 70 characters a line, however wide the window.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: cinema
                  ? MarqueeSpace.measureLarge
                  : MarqueeSpace.measure,
            ),
            child: Synopsis(
              description,
              style: cinema ? text.bodyLarge : text.body,
            ),
          ),
        ),
      ],
      GenreChips(item: item),
    ];

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        gutter,
        MarqueeSpace.m,
        gutter,
        0,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= _wideHeader;
          final cinema = box.maxWidth >= _cinemaHeader;
          final posterWidth = cinema
              ? 260.0
              : wide
              ? 220.0
              : 128.0;
          final poster = SizedBox(
            width: posterWidth,
            height: posterWidth * 1.5,
            child: _Poster(item: item),
          );
          if (cinema) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                poster,
                const SizedBox(width: MarqueeSpace.huge),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ...titleBlock(cinema: true),
                          ...extras(cinema: true),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: MarqueeSpace.huge),
                SizedBox(
                  width: 320,
                  child: AboutPanel(
                    item: item,
                    details: details,
                    unloaded: unloaded,
                  ),
                ),
              ],
            );
          }
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                poster,
                const SizedBox(width: MarqueeSpace.xxxl),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ...titleBlock(cinema: false),
                        ...extras(cinema: false),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The poster at the top: a long title grows downwards beside
              // it instead of pushing it down.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  poster,
                  const SizedBox(width: MarqueeSpace.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: titleBlock(cinema: false),
                    ),
                  ),
                ],
              ),
              ...extras(cinema: false),
            ],
          );
        },
      ),
    );
  }
}

Future<void> _open(String url) async {
  final uri = Uri.tryParse(url);
  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Play, or where to pick up (DESIGN.md §8): "Resume · 14 min left" for a
/// movie, "Resume · S2 E5 · 14 min left" for a series, or "Play · S2 E6"
/// after a finished episode (PLAYER.md §7.6).
class _PlayButton extends ConsumerWidget {
  const _PlayButton({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final episodes = item.isSeries
        ? ref.watch(seriesEpisodesProvider(item.seriesId))
        : null;
    final target = episodes != null
        ? playTarget(
            item,
            watched:
                ref.watch(seriesProgressProvider(item.seriesId)).value ??
                const {},
            episodes: episodes.list,
            savedOnly: episodes.savedOnly,
          )
        : playTarget(
            item,
            saved: ref.watch(watchProgressProvider(item.id)).value,
          );
    final request = target.request;
    final episode = target.episode;
    final label = [
      if (target.resume) l10n.resume else l10n.play,
      if (episode != null)
        l10n.seasonEpisodeShort(episode.season, episode.episode),
      if (target.left case final left?) minutesLeft(l10n, left),
    ].join(' · ');

    return FilledButton.icon(
      onPressed: () => playOrSay(context, ref, request),
      icon: const Icon(Icons.play_arrow_rounded, size: 20),
      label: Text(label),
    );
  }
}

/// The title's poster. A tap (or Enter) opens it full size, to zoom or save
/// (`showPosterViewer`); hover draws the poster card's ring.
class _Poster extends StatelessWidget {
  const _Poster({required this.item});

  final MediaItem item;

  static const _radius = BorderRadius.all(MarqueeRadius.poster);

  @override
  Widget build(BuildContext context) {
    final url = item.hdPosterUrl ?? item.posterUrl;
    final image = MediaImage(url: url, borderRadius: _radius);
    if (url == null) return image;
    // Its own node: merged into the header's, a screen reader would read
    // the whole header as the poster's button.
    return Semantics(container: true, child: _button(context, url, image));
  }

  Widget _button(BuildContext context, String url, Widget image) {
    return Pressable(
      onTap: () =>
          showPosterViewer(context, url: url, title: context.titleOf(item)),
      label: AppLocalizations.of(context).posterOpen,
      borderRadius: _radius,
      builder: (context, s) {
        final ring = s.focused
            ? context.palette.bulb
            : s.pressed
            ? context.palette.dust
            : s.hovered
            ? context.palette.velvetStrong
            : null;
        return AnimatedContainer(
          duration: stateDuration(context),
          curve: Curves.easeOut,
          foregroundDecoration: BoxDecoration(
            borderRadius: _radius,
            border: Border.all(
              color: ring ?? context.palette.velvetStrong.withAlpha(0),
              width: 2,
            ),
          ),
          child: image,
        );
      },
    );
  }
}
