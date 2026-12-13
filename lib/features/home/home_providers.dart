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

/// Whether Home is the Offline Home (docs/OFFLINE.md §4.5): Cinemana can't
/// be reached and Home has nothing loaded. Home loads behind it when
/// Cinemana is back, and takes its place once the hero is in (or has failed
/// for another reason). Phones, desktop and TV.
final offlineHomeProvider = NotifierProvider.autoDispose<OfflineHome, bool>(
  OfflineHome.new,
);

class OfflineHome extends Notifier<bool> {
  var _on = false;

  @override
  bool build() {
    final away = ref.watch(reachProvider.select((r) => r.isAway));
    // Watched even when hidden behind it, so they load again by themselves.
    final banners = ref.watch(bannersProvider);
    final groups = ref.watch(videoGroupsProvider);
    return _on =
        !banners.hasValue &&
        (away ? _on || !groups.hasValue : _on && banners.isLoading);
  }
}

/// Pull to refresh: reloads every Home section. Asks Cinemana first, and
/// keeps what is on screen when it can't be reached.
Future<void> refreshHome(WidgetRef ref) async {
  final reachability = ref.read(reachabilityProvider);
  await reachability.checkNow();
  if (!ref.context.mounted || reachability.value.isAway) return;
  ref
    ..invalidate(bannersProvider)
    ..invalidate(videoGroupsProvider)
    ..invalidate(genresProvider)
    ..invalidate(pagedMediaProvider);
  // Until the hero is back (or has failed)
  try {
    await ref.read(bannersProvider.future);
  } on Object {
    // The hero says why
  }
}
