import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../app/theme/marquee_colors.dart';
import '../../../app/theme/marquee_text.dart';
import '../../../app/widgets/bulb_loader.dart';
import '../../../app/widgets/error_view.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/reachability_providers.dart';

/// The top of the Offline Home (docs/OFFLINE.md §4.5), where the hero goes:
/// why Cinemana can't be reached, that the downloads still play, and Try
/// again. Once it's back, the loader, until the hero takes its place.
class OfflineNotice extends ConsumerStatefulWidget {
  const OfflineNotice({super.key, this.hasDownloads = false});

  final bool hasDownloads;

  @override
  ConsumerState<OfflineNotice> createState() => _OfflineNoticeState();
}

class _OfflineNoticeState extends ConsumerState<OfflineNotice> {
  /// Long enough to see that the tap did something: without a network the
  /// answer is there at once.
  static const _leastBusy = Duration(milliseconds: 500);

  bool _trying = false;
  Timer? _least;

  /// Why, the last time it was known: once Cinemana is back the message only
  /// keeps its room, which must not change.
  ({String title, String? text})? _why;

  @override
  void dispose() {
    _least?.cancel();
    super.dispose();
  }

  Future<void> _try() async {
    if (_trying) return;
    setState(() => _trying = true);
    final least = Completer<void>();
    _least = Timer(_leastBusy, least.complete);
    await ref.read(reachabilityProvider).checkNow();
    await least.future;
    if (mounted) setState(() => _trying = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = MarqueeText.of(context);
    final state = ref.watch(reachProvider.select((r) => r.state));
    final health = ref.watch(cinemanaHealthProvider).value;
    if (state.isAway) _why = awayMessage(l10n, state, health);
    final why = _why ?? awayMessage(l10n, state, health);
    final gutter = MarqueeSpace.gutter(MediaQuery.sizeOf(context).width);
    final line = text.body.copyWith(color: MarqueeColors.creamSoft);
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: gutter,
        vertical: MarqueeSpace.xxl,
      ),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          // Keeps its room, so the rows under it stay where they are.
          Visibility(
            visible: state.isAway,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: ErrorView(
              error: const ApiException(ApiErrorKind.unreachable),
              busy: _trying,
              onRetry: _try,
              message: Semantics(
                liveRegion: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: MarqueeSpace.measure,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text.arabic ? why.title : why.title.toUpperCase(),
                        style: text.displayLarge,
                      ),
                      const SizedBox(height: MarqueeSpace.s),
                      if (why.text case final more?) Text(more, style: line),
                      if (widget.hasDownloads)
                        Text(l10n.offlineDownloadsPlay, style: line),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!state.isAway) const BulbLoader(),
        ],
      ),
    );
  }
}
