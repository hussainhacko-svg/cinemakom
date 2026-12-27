import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/error_view.dart';
import '../../core/network/reachability_providers.dart';
import '../../data/models/playback_request.dart';
import '../../features/downloads/download_flow.dart';
import '../tv_navigation.dart';
import 'tv_choice_panel.dart';

/// Plays [request]. What isn't downloaded can't play while Cinemana can't be
/// reached: a panel says so, and it looks whether it's back
/// (docs/OFFLINE.md §4.5).
void tvPlayOrSay(BuildContext context, WidgetRef ref, PlaybackRequest request) {
  if (!ref.read(needsConnectionProvider(request.videoId))) {
    return tvOpenPlayer(context, request);
  }
  tvSayAway(context, ref);
}

/// A panel saying why Cinemana can't be reached; it looks whether it's back.
void tvSayAway(BuildContext context, WidgetRef ref) {
  unawaited(ref.read(reachabilityProvider).checkNow());
  final l10n = AppLocalizations.of(context);
  final why = awayMessage(
    l10n,
    ref.read(reachProvider).state,
    ref.read(cinemanaHealthProvider).value,
  );
  unawaited(
    showTvChoicePanel<bool>(
      context,
      title: why.title,
      subtitle: why.text,
      choices: [TvChoice(true, l10n.tvOk)],
    ),
  );
}
