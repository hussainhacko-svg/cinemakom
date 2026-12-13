import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/catalog_providers.dart';
import '../../core/network/reachability_providers.dart';
import '../../data/models/catalog_models.dart';
import '../../data/models/media_item.dart';
import '../../data/paging/paged_media.dart';
import '../../data/repositories/catalog_repository.dart';

/// How many banners the hero shows. The API returns its whole promotion
/// history (85 at level 0, docs/API.md): a few picked titles first, then
/// recent promotions newest first. The first ones are the ones that matter.
const heroBannerCap = 10;

/// The hero carousel: the first [heroBannerCap] banners with wide covers.
final bannersProvider = FutureProvider.autoDispose<List<MediaItem>>((
  ref,
) async {
  final banners = await ref.orWhenBack(
    ref.read(catalogRepositoryProvider).banners,
  );
  // A banner without its wide cover can't be shown in the hero.
  return [
    for (final b in banners)
      if (b.backdropUrl != null) b,
  ].take(heroBannerCap).toList();
});

/// The curated rows, named in the UI language.
final videoGroupsProvider = FutureProvider.autoDispose<List<VideoGroup>>((ref) {
  final language = ref.watch(apiLanguageProvider);
  return ref.orWhenBack(
    () => ref.read(catalogRepositoryProvider).videoGroups(language),
  );
});

/// Pull to refresh: reloads every Home section.
void refreshHome(WidgetRef ref) => tryAgain(
  ref,
  () => ref
    ..invalidate(bannersProvider)
    ..invalidate(videoGroupsProvider)
    ..invalidate(genresProvider)
    ..invalidate(pagedMediaProvider),
);
