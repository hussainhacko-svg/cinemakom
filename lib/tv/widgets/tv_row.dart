import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../app/widgets/error_view.dart';
import '../../app/widgets/row_fill.dart';
import '../../data/models/media_item.dart';
import '../focus/tv_zone.dart';
import '../theme/tv_space.dart';
import '../theme/tv_text.dart';
import 'tv_button.dart';
import 'tv_poster_card.dart';

/// A section title ("LATEST MOVIES"): uppercase in Latin only.
class TvSectionTitle extends StatelessWidget {
  const TvSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final text = MarqueeTvText.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: TvSpace.safeH,
        end: TvSpace.safeH,
      ),
      child: Text(
        text.arabic ? title : title.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.sectionTitle,
      ),
    );
  }
}

/// A row of posters (the Home rows design), zone [order] of its screen: the
/// header (not focusable), the cards, and "See all" as the last card when
/// [onSeeAll] is set. Loading shows `booth` blocks (not focusable, R5); a
/// failed load shows the error with Try again in place of the cards; an
/// empty row shows nothing. It's [TvSpace.rowExtent] tall with the gap under
/// it, so rows follow each other with no space between.
///
/// A row that comes in while the page moves gets its cards over a few frames
/// ([RowFill]): whole, it took 24 ms on the TCL. The first two are there at
/// once, so focus always has where to land.
class TvPosterRow extends StatefulWidget {
  const TvPosterRow({
    super.key,
    required this.order,
    required this.title,
    required this.items,
    this.onOpen = _nothing,
    this.onSeeAll,
    this.loading = false,
    this.error,
    this.onRetry,
    this.noteOf,
    this.card,
    this.initial = false,
    this.withTop = false,
  });

  final int order;
  final String title;
  final List<MediaItem> items;
  final void Function(MediaItem item) onOpen;
  final VoidCallback? onSeeAll;
  final bool loading;
  final Object? error;
  final VoidCallback? onRetry;

  /// A card's note, instead of its year and genre.
  final String? Function(MediaItem item)? noteOf;

  /// Builds the card at an index (at [TvPosterSize.row]) instead of a plain
  /// [TvPosterCard].
  final Widget Function(int index)? card;

  /// See [TvZone.initial] and [TvZone.withTop].
  final bool initial;
  final bool withTop;

  static void _nothing(MediaItem _) {}

  @override
  State<TvPosterRow> createState() => _TvPosterRowState();
}

class _TvPosterRowState extends State<TvPosterRow> {
  final _fill = RowFill();
  bool _began = false;

  void _fillIfMoving() {
    final page = Scrollable.maybeOf(context)?.position;
    if (page?.isScrollingNotifier.value ?? false) _fill.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_began) return;
    _began = true;
    _fillIfMoving();
  }

  @override
  void didUpdateWidget(TvPosterRow old) {
    super.didUpdateWidget(old);
    if (old.items.isEmpty && widget.items.isNotEmpty) _fillIfMoving();
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TvPosterRow(
      :order,
      :title,
      :items,
      :onOpen,
      :onSeeAll,
      :loading,
      :error,
      :onRetry,
      :initial,
      :withTop,
    ) = widget;
    if (items.isEmpty && !loading && error == null) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final text = MarqueeTvText.of(context);
    final Widget body;
    if (items.isEmpty && error != null) {
      body = Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          TvSpace.safeH,
          TvPosterSize.rowGrowRoom,
          TvSpace.safeH,
          20,
        ),
        child: Row(
          children: [
            Flexible(
              child: ErrorText(
                error,
                style: text.body.copyWith(color: context.palette.dust),
              ),
            ),
            const SizedBox(width: 20),
            TvZone.row(
              order: order,
              child: TvButton(index: 0, label: l10n.retry, onSelect: onRetry),
            ),
          ],
        ),
      );
    } else {
      final count = loading && items.isEmpty
          ? 8
          : items.length + (onSeeAll != null ? 1 : 0);
      const placeholder = TvPosterPlaceholder(size: TvPosterSize.row);
      body = Expanded(
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          padding: const EdgeInsetsDirectional.fromSTEB(
            TvSpace.safeH,
            TvPosterSize.rowGrowRoom,
            TvSpace.safeH,
            0,
          ),
          itemExtent: TvPosterSize.row.width + TvPoster.gap,
          itemCount: count,
          itemBuilder: (context, i) {
            if (items.isEmpty) return placeholder;
            return RowFillCard(
              fill: _fill,
              index: i,
              placeholder: placeholder,
              builder: (context) => Align(
                alignment: AlignmentDirectional.topStart,
                child: i < items.length
                    ? widget.card?.call(i) ??
                          TvPosterCard(
                            index: i,
                            item: items[i],
                            size: TvPosterSize.row,
                            note: widget.noteOf?.call(items[i]),
                            onSelect: () => onOpen(items[i]),
                          )
                    : TvSeeAllCard(index: i, onSelect: onSeeAll!),
              ),
            );
          },
        ),
      );
      // The title is inside the zone, so the page scrolls it, not the
      // posters, to the top keyline (R10) and it isn't pushed against the
      // screen edge.
      return TvZone.row(
        order: order,
        initial: initial,
        withTop: withTop,
        child: SizedBox(
          height: TvSpace.rowExtent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [TvSectionTitle(title), body],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [TvSectionTitle(title), body],
    );
  }
}
