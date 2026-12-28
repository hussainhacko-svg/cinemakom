import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/navigation.dart';
import '../../app/widgets/error_view.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/reachability_providers.dart';
import '../../core/platform/platform_info.dart';
import '../../data/models/playback_request.dart';
import 'download_flow.dart';
import 'folder_access.dart';

/// Plays [request]. What isn't downloaded can't play while Cinemana can't be
/// reached: it says so instead of turning the phone to a player with an
/// error, and looks whether it's back (docs/OFFLINE.md §4.5).
void playOrSay(BuildContext context, WidgetRef ref, PlaybackRequest request) {
  if (ref.read(needsConnectionProvider(request.videoId))) {
    return sayAway(context, ref);
  }
  if (!isTouchMobile || !ref.read(isDownloadedProvider(request.videoId))) {
    return openPlayer(context, request);
  }
  unawaited(_playSaved(context, ref, request));
}

/// Plays a download. One from before a reinstall needs the user's OK for
/// its folder first; without it, it streams while Cinemana is there.
Future<void> _playSaved(
  BuildContext context,
  WidgetRef ref,
  PlaybackRequest request,
) async {
  final away = ref.read(reachProvider).isAway;
  final allowed = await allowSavedFiles(context, ref, [
    request.videoId,
  ], quietly: !away);
  if (context.mounted && (allowed || !away)) openPlayer(context, request);
}

/// Says why Cinemana can't be reached, and looks whether it's back.
void sayAway(BuildContext context, WidgetRef ref) {
  unawaited(ref.read(reachabilityProvider).checkNow());
  final message = errorMessage(
    AppLocalizations.of(context),
    const ApiException(ApiErrorKind.unreachable),
    reach: ref.read(reachProvider).state,
    health: ref.read(cinemanaHealthProvider).value,
  );
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
