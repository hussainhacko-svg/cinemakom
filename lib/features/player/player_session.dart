import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/widgets/media_image.dart' show networkImagesProvider;
import '../../core/platform/platform_info.dart';
import '../../core/player/audio_focus.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import 'player_controller.dart';
import 'player_labels.dart' show subtitleLabel, subtitleLanguageLabel;
import 'player_state.dart';
import 'quality.dart';
import 'widgets/seek_preview_frame.dart';

/// What a player screen does whatever it looks like, for the phone and
/// desktop player and the TV player (no layout): it saves the progress when
/// the app leaves the screen, follows the audio focus, keeps the screen on
/// while playing, and says what the playback session did in short notes.
///
/// The screen calls [listenToSession] in its build.
mixin PlayerSession<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  static const _bufferingDelay = Duration(milliseconds: 300);
  static const _resumedFor = Duration(seconds: 5);

  PlaybackRequest get request;

  /// Playback started or stopped.
  void onPlaying(bool playing);

  /// A quality was lowered, or the subtitles failed: [text] says so.
  void showNote(String text);

  /// Buffering for longer than a short stall.
  bool showBuffering = false;

  /// Calls, other apps and unplugged headphones pause playback (Android).
  AudioFocus? _audio;
  Timer? _bufferingTimer;
  Timer? _resumedTimer;

  /// Kept for dispose, where `ref` can't be used.
  late final PlayerController _session;
  late final AppLifecycleListener _lifecycle;

  PlayerController get controller =>
      ref.read(playerControllerProvider(request).notifier);
  PlayerState get playerState => ref.read(playerControllerProvider(request));

  @override
  void initState() {
    super.initState();
    _session = controller;
    // Progress survives the app being killed in the background.
    _lifecycle = AppLifecycleListener(
      onInactive: () => _session.saveProgress(),
      onHide: () => _session.saveProgress(),
    );
    if (isMobile) {
      _audio = AudioFocus(
        onPause: () => _session.pause(),
        onResume: () => _session.play(),
      );
      unawaited(_audio!.start());
    }
  }

  @override
  void dispose() {
    _session.saveProgress();
    _lifecycle.dispose();
    _bufferingTimer?.cancel();
    _resumedTimer?.cancel();
    unawaited(_audio?.dispose());
    unawaited(_wakelock(on: false));
    super.dispose();
  }

  void listenToSession(AppLocalizations l10n) {
    final provider = playerControllerProvider(request);
    ref
      ..listen(provider.select((s) => s.playing), (_, playing) {
        unawaited(_wakelock(on: playing));
        _audio?.playing(playing);
        onPlaying(playing);
      })
      ..listen(provider.select((s) => s.buffering), (_, buffering) {
        _bufferingTimer?.cancel();
        if (!buffering) {
          if (showBuffering) setState(() => showBuffering = false);
          return;
        }
        // Short stalls don't flash the loader.
        _bufferingTimer = Timer(_bufferingDelay, () {
          if (mounted && playerState.buffering) {
            setState(() => showBuffering = true);
          }
        });
      })
      ..listen(provider.select((s) => s.seekPreview), (_, preview) {
        if (preview != null) _prefetch(preview);
      })
      ..listen(provider.select((s) => s.loweredFrom), (_, from) {
        final to = playerState.quality;
        if (from == null || to == null) return;
        showNote(
          (playerState.loweredWhy == QualityDrop.stream
              ? l10n.playerQualityFailed
              : l10n.playerQualityLowered)(
            qualityChipLabel(from),
            qualityChipLabel(to),
          ),
        );
      })
      ..listen(provider.select((s) => s.subtitleFailed), (_, failed) {
        if (failed) showNote(l10n.playerSubtitlesFailed);
      })
      ..listen(provider.select((s) => s.phase), (_, phase) {
        if (phase == PlayerPhase.ready) _sayMissingSubtitle(l10n);
        // "Resuming from …" stays 5 s once the video plays.
        if (phase == PlayerPhase.ready && playerState.resumedFrom != null) {
          _resumedTimer?.cancel();
          _resumedTimer = Timer(_resumedFor, () {
            if (mounted) controller.dismissResumed();
          });
        }
      });
  }

  /// "No Arabic subtitles. Available: English", once the video plays.
  void _sayMissingSubtitle(AppLocalizations l10n) {
    final missing = playerState.missingSubtitle;
    if (missing == null) return;
    final others = [
      for (final o in playerState.subtitles)
        if (!o.isOff) subtitleLabel(l10n, o),
    ];
    controller.missingSubtitleSaid();
    showNote(
      others.isEmpty
          ? l10n.playerNoSubtitles
          : l10n.playerSubtitleMissing(
              subtitleLanguageLabel(l10n, missing),
              others.join(l10n.listSeparator),
            ),
    );
  }

  /// The sprite sheet under the playhead and the next one, so the first
  /// scrub shows frames at once (PLAYER.md §7.8).
  void _prefetch(SeekPreview preview) {
    if (!ref.read(networkImagesProvider)) return;
    final urls = preview.sheetUrls;
    final here = preview.frameAt(controller.position.value)?.url;
    final from = here == null ? 0 : urls.indexOf(here).clamp(0, urls.length);
    for (final url in urls.skip(from).take(2)) {
      unawaited(
        precacheImage(seekSheetImage(url), context, onError: (_, _) {}),
      );
    }
  }
}

/// Keeps the screen on while playing. A missing plugin (tests, odd
/// platforms) just means no wakelock.
Future<void> _wakelock({required bool on}) async {
  if (isAppleTv) {
    await setAppleTvWakelock(on: on);
    return;
  }
  try {
    await (on ? WakelockPlus.enable() : WakelockPlus.disable());
  } on Object {
    // Not available here.
  }
}
