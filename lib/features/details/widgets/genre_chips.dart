import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/catalog_providers.dart';
import '../../../app/navigation.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/media_text.dart';
import '../../../app/widgets/pressable.dart';
import '../../../data/models/catalog_models.dart';
import '../../../data/models/media_item.dart';

/// The title's genres as pills; each opens its genre page. The API sends
/// genre names without IDs, so they are matched to the genre list by name.
class GenreChips extends ConsumerWidget {
  const GenreChips({super.key, required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arabic = context.isArabicUi;
    final text = MarqueeText.of(context);
    final genres = ref.watch(genresProvider).value ?? const <Category>[];
    Category? match(String? en, String? ar) {
      for (final g in genres) {
        if ((en != null && g.name.en == en) ||
            (ar != null && g.name.ar == ar)) {
          return g;
        }
      }
      return null;
    }

    final chips = [
      for (final c in item.categories)
        if (c.resolve(arabic: arabic) case final name?)
          (name, match(c.en, c.ar)),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: MarqueeSpace.m),
      child: Wrap(
        spacing: MarqueeSpace.s,
        runSpacing: MarqueeSpace.s,
        children: [
          for (final (name, genre) in chips)
            Pressable(
              onTap: genre == null ? null : () => openGenre(context, genre),
              borderRadius: pillRadius,
              surface: (context, s, child) => Material(
                color: Colors.transparent,
                shape: StadiumBorder(
                  side: chipBorder(s, context.palette.velvet, context.palette),
                ),
                clipBehavior: Clip.antiAlias,
                animationDuration: stateDuration(context),
                child: child,
              ),
              builder: (context, s) => StateLayer(
                states: s,
                borderRadius: pillRadius,
                hoverColor: context.palette.booth,
                pressColor: context.palette.boothRaised,
                focusRing: false,
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Text(
                    name,
                    style: text.label
                        .copyWith(fontSize: 13)
                        .withWeight(FontWeight.w500),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
