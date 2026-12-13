import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../downloads/connectivity_monitor.dart';
import '../storage/image_cache.dart';
import '../storage/saved_posters.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'reachability.dart';

export 'reachability.dart' show Reach, ReachState;

/// Whether Cinemana can be reached. It does nothing until
/// [connectionWatchProvider] starts it.
final reachabilityProvider = Provider<Reachability>((ref) {
  final reachability = Reachability(
    check: (limit) => cinemanaAnswers(
      Uri.parse(ApiClient.baseUrl).resolve('/'),
      ApiClient.defaultHeaders['User-Agent']!,
      limit,
    ),
    networks: () => ref.read(connectivityMonitorProvider).networks,
  );
  ref.onDispose(reachability.dispose);
  return reachability;
});

/// What [reachabilityProvider] knows, for the screens.
final reachProvider = NotifierProvider<ReachNotifier, Reach>(ReachNotifier.new);

class ReachNotifier extends Notifier<Reach> {
  @override
  Reach build() {
    final reachability = ref.watch(reachabilityProvider);
    final sub = reachability.changes.listen((r) => state = r);
    ref.onDispose(sub.cancel);
    return reachability.value;
  }
}

/// Runs [reachabilityProvider] while the app does: both apps' roots watch
/// it. On desktop a window that only lost the focus is still on screen.
final connectionWatchProvider = Provider<void>((ref) {
  final reachability = ref.watch(reachabilityProvider);
  final lifecycle = AppLifecycleListener(
    onStateChange: (state) => reachability.setInFront(
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive,
    ),
  );
  bool away() => reachability.value.isAway;
  imagesAway = away;
  final saved = ref.watch(savedPostersProvider).find;
  savedImage = saved;
  ref.onDispose(() {
    lifecycle.dispose();
    if (imagesAway == away) imagesAway = null;
    if (savedImage == saved) savedImage = null;
  });
  reachability.start();
});

/// "Try again": asks Cinemana once more, then runs [retry], whose requests
/// wait for that answer (`ApiClient.fetch`).
void tryAgain(WidgetRef ref, VoidCallback retry) {
  unawaited(ref.read(reachabilityProvider).checkNow());
  retry();
}

/// Loading again by itself once Cinemana is back (docs/OFFLINE.md §4.6). In
/// the providers, so the phone's, the desktop's and the TV's screens all get
/// it. A provider nothing shows waits until something does (Riverpod pauses
/// it, and its listeners with it).
extension ComesBack on Ref {
  /// Runs [load]. When it fails because Cinemana couldn't be reached, this
  /// provider loads again once it can.
  Future<T> orWhenBack<T>(Future<T> Function() load) async {
    while (true) {
      final since = read(reachProvider).returns;
      try {
        return await load();
      } on ApiException catch (e) {
        if (!e.isConnection || !mounted) rethrow;
        // It came back while this was still failing
        if (read(reachProvider).returns != since) continue;
        whenBack(invalidateSelf);
        rethrow;
      }
    }
  }

  /// Runs [run] once, the next time Cinemana is back.
  ProviderSubscription<int> whenBack(void Function() run) {
    late final ProviderSubscription<int> sub;
    sub = listen(reachProvider.select((r) => r.returns), (_, _) {
      sub.close();
      run();
    });
    return sub;
  }
}
