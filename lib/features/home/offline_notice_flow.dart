import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/error_view.dart';
import '../../core/network/reachability_providers.dart';

/// The message at the top of the Offline Home (docs/OFFLINE.md §4.5) without
/// its layout: why, and Try again. Phones, desktop and TV.
mixin OfflineNoticeFlow<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  /// Long enough to see that the press did something: without a network the
  /// answer is there at once.
  static const _leastBusy = Duration(milliseconds: 500);

  Timer? _least;

  /// Try again is asking now.
  bool trying = false;

  /// Why, the last time it was known: once Cinemana is back the message only
  /// keeps its room, which must not change.
  ({String title, String? text})? _why;

  @override
  void dispose() {
    _least?.cancel();
    super.dispose();
  }

  Future<void> tryNow() async {
    if (trying) return;
    setState(() => trying = true);
    final least = Completer<void>();
    _least = Timer(_leastBusy, least.complete);
    ref.invalidate(cinemanaHealthProvider);
    await ref.read(reachabilityProvider).checkNow();
    await least.future;
    if (mounted) setState(() => trying = false);
  }

  /// What to say, kept up to date; `away` is false once Cinemana is back and
  /// Home is on its way. Call it in `build`.
  ({String title, String? text, bool away}) watchWhy(AppLocalizations l10n) {
    final state = ref.watch(reachProvider.select((r) => r.state));
    final health = ref.watch(cinemanaHealthProvider).value;
    if (state.isAway) _why = awayMessage(l10n, state, health);
    final why = _why ?? awayMessage(l10n, state, health);
    return (title: why.title, text: why.text, away: state.isAway);
  }
}
