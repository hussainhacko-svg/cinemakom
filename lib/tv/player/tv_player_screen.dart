import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../core/storage/preferences.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import '../../features/player/player_controller.dart';
import '../../features/player/player_labels.dart';
import '../../features/player/player_session.dart';
import '../../features/player/player_state.dart';
import '../../features/player/up_next.dart';
import '../../features/player/widgets/subtitle_layer.dart';
import '../focus/tv_back.dart';
import '../focus/tv_focusable.dart';
import '../focus/tv_screen.dart';
import '../focus/tv_zone.dart';
import '../theme/tv_space.dart';
import '../tv_keys.dart';
import '../widgets/tv_choice_panel.dart';
import 'tv_player_cards.dart';
import 'tv_player_controls.dart';
import 'tv_player_overlay.dart';
import 'tv_player_panels.dart';
import 'tv_seek.dart';

/// The TV player (docs/TV.md §8, the TV player designs): the same
/// [PlayerController] and engine as the phone, driven by the remote.
///
/// **Controls hidden** (watching): OK pauses (or plays) and shows them;
/// Left and Right seek (held: 10 s steps, then 30 s, then 60 s) with the
/// frame and the time over the bar, playing from there 600 ms after the last
/// key; Up and Down show the controls; Back, pressed twice, leaves. Skip
/// intro and Up next take the focus when they appear, so OK acts on them
/// (owner's choice).
///
/// **Controls shown**: the chips at the top (each opens a panel), then the
/// row above the bar (Start over, Skip intro or Up next), the seek bar
/// (Left and Right scrub, OK or 600 ms plays from there, Up and Down leave
/// it without seeking), and the buttons: −10 s, Play/Pause (focus starts
/// here), +10 s, Episodes and Next episode. They hide after 5 s without a
/// key while playing; Back hides them first.
///
/// The media keys always work, over the panels too. The seek bar, the times
/// and the ±10 s buttons keep their physical places in Arabic (PLAYER.md
/// §2); the rest follows start and end.
class TvPlayerScreen extends ConsumerStatefulWidget {
  const TvPlayerScreen({super.key, required this.request});

  final PlaybackRequest request;

  static const hideAfter = Duration(seconds: 5);

  @override
  ConsumerState<TvPlayerScreen> createState() => _TvPlayerScreenState();
}

class _TvPlayerScreenState extends ConsumerState<TvPlayerScreen>
    with PlayerSession {
  static const _noteFor = Duration(seconds: 4);

  bool _visible = true;

  /// Counts the times the controls showed: each time they're built afresh,
  /// so Play/Pause takes the focus again.
  int _shows = 0;
  bool _panelOpen = false;
  String? _note;
  Timer? _hideTimer;
  Timer? _noteTimer;

  /// Runs while another Back leaves ([_back]).
  Timer? _leaveTimer;

  late final TvScrub _scrub = TvScrub(
    onCommit: (to) {
      unawaited(controller.seek(to));
      _scheduleHide();
    },
  );

  @override
  PlaybackRequest get request => widget.request;

  @override
  void initState() {
    super.initState();
    TvMedia.handler = _media;
    HardwareKeyboard.instance.addHandler(_anyKey);
  }

  @override
  void dispose() {
    if (TvMedia.handler == _media) TvMedia.handler = null;
    HardwareKeyboard.instance.removeHandler(_anyKey);
    _hideTimer?.cancel();
    _noteTimer?.cancel();
    _leaveTimer?.cancel();
    _scrub.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Showing and hiding the controls

  /// Any key: someone is watching ("Still watching?" waits), and the
  /// controls stay a while longer.
  bool _anyKey(KeyEvent event) {
    if (event is KeyDownEvent && mounted) {
      controller.noteActivity();
      if (!tvBackKeys.contains(event.logicalKey)) _stay();
      if (_visible) _scheduleHide();
    }
    return false;
  }

  void _show() {
    if (!_visible) {
      setState(() {
        _visible = true;
        _shows++;
      });
    }
    _scheduleHide();
  }

  void _hide() {
    _hideTimer?.cancel();
    if (_visible) setState(() => _visible = false);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!playerState.playing || _panelOpen || _scrub.active) return;
    _hideTimer = Timer(TvPlayerScreen.hideAfter, () {
      if (mounted && playerState.playing && !_panelOpen && !_scrub.active) {
        _hide();
      }
    });
  }

  /// Back, before it leaves the player: a seek in progress stays where the
  /// video is, then shown controls hide, and only a second Back in a row
  /// leaves, so one pressed by mistake between seeks doesn't (docs/TV.md
  /// §8.1). A video that ended or can't play has nothing to lose: it leaves.
  bool _back() {
    if (_scrub.active) {
      _scrub.cancel();
      _scheduleHide();
      return true;
    }
    final phase = playerState.phase;
    if (phase == PlayerPhase.failed) return false;
    if (_visible) {
      // The first of the two, with no note over the video just uncovered.
      _hide();
      _nextBackLeaves();
      return true;
    }
    if (phase == PlayerPhase.ended || (_leaveTimer?.isActive ?? false)) {
      return false;
    }
    _nextBackLeaves();
    showNote(AppLocalizations.of(context).tvBackAgainLeaves);
    return true;
  }

  void _nextBackLeaves() {
    _leaveTimer?.cancel();
    _leaveTimer = Timer(_noteFor, () {});
  }

  /// Another key: they stay, and the next Back is the first again.
  void _stay() {
    if (!(_leaveTimer?.isActive ?? false)) return;
    _leaveTimer?.cancel();
    if (_note == AppLocalizations.of(context).tvBackAgainLeaves) {
      _noteTimer?.cancel();
      setState(() => _note = null);
    }
  }

  void _leave() => Navigator.of(context).maybePop();

  // ---------------------------------------------------------------------------
  // Keys

  void _media(TvMediaKey key) {
    switch (key) {
      case TvMediaKey.playPause:
        unawaited(controller.togglePlay());
      case TvMediaKey.play:
        unawaited(controller.play());
      case TvMediaKey.pause:
        unawaited(controller.pause());
      case TvMediaKey.rewind:
        _seekStep(forward: false, repeat: false);
      case TvMediaKey.fastForward:
        _seekStep(forward: true, repeat: false);
      case TvMediaKey.next:
        if (playerState.nextEpisode != null) unawaited(controller.playNext());
    }
  }

  void _seekStep({required bool forward, required bool repeat}) {
    final state = playerState;
    if (state.duration <= Duration.zero || state.phase == PlayerPhase.failed) {
      return;
    }
    _hideTimer?.cancel();
    _scrub.step(
      first: ref.read(settingsProvider).skipStep.duration,
      forward: forward,
      repeat: repeat,
      position: controller.position.value,
      duration: state.duration,
    );
  }

  /// Keys on the video (and on Skip intro while the controls are hidden):
  /// Left and Right seek, Up and Down show the controls.
  KeyEventResult _watchingKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      if (event is! KeyUpEvent) {
        _seekStep(
          forward: key == LogicalKeyboardKey.arrowRight,
          repeat: event is KeyRepeatEvent,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent) _showFromWatching();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Keys on the Up next card while the controls are hidden: Left and Right
  /// move between its buttons, Up and Down show the controls.
  KeyEventResult _cardKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent) _showFromWatching();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _showFromWatching() {
    if (_scrub.active) _scrub.commit();
    _show();
  }

  /// OK on the video: plays from the seek target, else pauses (or plays)
  /// and shows the controls.
  void _watchingOk() {
    if (_scrub.active) return _scrub.commit();
    unawaited(controller.togglePlay());
    _show();
  }

  /// Keys on the seek bar: Left and Right scrub; Up and Down leave it
  /// without seeking (the zone moves on).
  KeyEventResult _barKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      if (event is! KeyUpEvent) {
        _seekStep(
          forward: key == LogicalKeyboardKey.arrowRight,
          repeat: event is KeyRepeatEvent,
        );
      }
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown) &&
        event is KeyDownEvent &&
        _scrub.active) {
      _scrub.cancel();
      _scheduleHide();
    }
    return KeyEventResult.ignored;
  }

  /// OK on the seek bar: plays from the target, else plays or pauses.
  void _barOk() {
    if (_scrub.active) return _scrub.commit();
    unawaited(controller.togglePlay());
  }

  // ---------------------------------------------------------------------------
  // Panels (each chip opens one; the controls stay while it's open)

  Future<void> _panel(Future<void> Function() open) async {
    _panelOpen = true;
    _hideTimer?.cancel();
    await open();
    _panelOpen = false;
    if (mounted) _scheduleHide();
  }

  Future<void> _subtitles() =>
      _panel(() => showTvSubtitlePanel(context, request));

  Future<void> _quality(AppLocalizations l10n) => _panel(() async {
    final state = playerState;
    final picked = await showTvChoicePanel<VideoSource>(
      context,
      title: l10n.playerQuality,
      width: tvPlayerPanelWidth,
      scrim: tvPlayerScrim,
      selected: state.quality,
      choices: [
        for (final s in state.sources)
          TvChoice(
            s,
            s.label,
            detail: s.height == 2160 ? l10n.quality4kCaption : null,
          ),
      ],
    );
    if (picked != null) await controller.selectQuality(picked);
  });

  Future<void> _speed(AppLocalizations l10n) => _panel(() async {
    final picked = await showTvChoicePanel<double>(
      context,
      title: l10n.playerSpeed,
      width: tvPlayerPanelWidth,
      scrim: tvPlayerScrim,
      selected: playerState.speed,
      choices: [for (final s in playerSpeeds) TvChoice(s, speedLabel(s))],
    );
    if (picked != null) await controller.setSpeed(picked);
  });

  Future<void> _fit(AppLocalizations l10n) => _panel(() async {
    final picked = await showTvChoicePanel<VideoFit>(
      context,
      title: l10n.playerScreenFit,
      width: tvPlayerPanelWidth,
      scrim: tvPlayerScrim,
      selected: playerState.fit,
      choices: [
        for (final f in VideoFit.values) TvChoice(f, fitLabel(l10n, f)),
      ],
    );
    if (picked != null) controller.setFit(picked);
  });

  Future<void> _episodes() => _panel(() async {
    final state = playerState;
    final picked = await showTvEpisodesPanel(
      context,
      request: request,
      currentId: state.videoId,
      episodes: state.episodes,
    );
    if (picked != null && picked.id != playerState.videoId) {
      await controller.playEpisode(picked);
    }
  });

  // ---------------------------------------------------------------------------

  @override
  void showNote(String text) {
    _noteTimer?.cancel();
    setState(() => _note = text);
    _noteTimer = Timer(_noteFor, () {
      if (mounted) setState(() => _note = null);
    });
  }

  @override
  void onPlaying(bool playing) {
    if (playing) {
      _scheduleHide();
    } else {
      _show();
    }
  }

  void _listen(AppLocalizations l10n) {
    listenToSession(l10n);
    final provider = playerControllerProvider(request);
    ref
      ..listen(provider.select((s) => s.upNext), (_, upNext) {
        // "Still watching?" needs an answer: the controls, with Play now
        // focused.
        if (upNext == UpNext.stillWatching) {
          setState(() {
            _visible = true;
            _shows++;
          });
        }
      })
      ..listen(provider.select((s) => s.phase), (_, phase) {
        if (phase == PlayerPhase.failed) {
          _scrub.cancel();
          _hide();
        }
        if (phase == PlayerPhase.ended) _show();
      });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(playerControllerProvider(request));
    final (subtitleScale, subtitleBackground, subtitlePosition) = ref.watch(
      settingsProvider.select(
        (s) => (s.subtitleSize.scale, s.subtitleBackground, s.subtitlePosition),
      ),
    );
    _listen(l10n);

    final phase = state.phase;
    final failed = phase == PlayerPhase.failed;
    final busy =
        !failed &&
        (phase == PlayerPhase.loading ||
            phase == PlayerPhase.recovering ||
            (showBuffering && state.buffering));
    final next = state.nextEpisode;
    // On TV the card waits for the countdown (the last 10 s, or the end of
    // the file), so it doesn't cover the credits' last minutes; the earlier
    // "card" stage shows nothing here (owner's call, 2026-11-21). Next
    // episode in the controls still works.
    final upNext =
        next != null &&
        (state.upNext == UpNext.countdown ||
            state.upNext == UpNext.offer ||
            state.upNext == UpNext.stillWatching) &&
        !failed;
    final intro = state.intro != null && phase == PlayerPhase.ready && !upNext;
    final resumed = state.resumedFrom != null && phase == PlayerPhase.ready;
    final watching = !_visible && !failed;
    // With the controls hidden, a pinned Skip intro or the Up next card
    // takes the focus from the video.
    final pinned = watching && (upNext || (intro && state.introPinned));

    return TvScreen(
      builder: (context, scroll) => TvBack(
        onBack: _back,
        child: ColoredBox(
          // The video under the app shows through (PlayerEngine.videoUnderApp:
          // the TV UI on Linux).
          color: controller.engine.videoUnderApp
              ? const Color(0x00000000)
              : context.palette.screen,
          child: Stack(
            fit: StackFit.expand,
            children: [
              controller.engine.buildVideo(
                fit: switch (state.fit) {
                  VideoFit.fit => BoxFit.contain,
                  VideoFit.fill => BoxFit.cover,
                  VideoFit.stretch => BoxFit.fill,
                },
              ),
              SubtitleLayer(
                lines: controller.subtitleLines,
                lifted: _visible && !failed,
                liftedBy: tvAboveBar + 8,
                scale: subtitleScale,
                direction: state.subtitleDirection.forced,
                background: subtitleBackground,
                position: subtitlePosition,
                aspectRatio: state.fit == VideoFit.fit
                    ? state.aspectRatio
                    : null,
              ),
              if (watching)
                TvZone.row(
                  order: 0,
                  keyline: 0,
                  child: TvFocusable(
                    index: 0,
                    label: l10n.tvPlayerVideo,
                    autofocus: !pinned,
                    onKey: _watchingKey,
                    onSelect: _watchingOk,
                    builder: (_, _) => const SizedBox.expand(),
                  ),
                ),
              // The controls fade; hidden, nothing in them can take focus
              // (R5). Each showing builds them afresh, focused on Play/Pause.
              // Keyed: hiding them adds the Video target before them, and an
              // unkeyed fade would be rebuilt at its end value, never fading.
              ExcludeFocus(
                key: const ValueKey('controls'),
                excluding: !_visible || failed,
                child: AnimatedOpacity(
                  opacity: _visible && !failed ? 1 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : controlsFade,
                  curve: TvFocusStyle.curve,
                  child: KeyedSubtree(
                    key: ValueKey(_shows),
                    child: TvPlayerOverlay(
                      request: request,
                      state: state,
                      controller: controller,
                      scrub: _scrub,
                      visible: _visible,
                      upNext: upNext,
                      intro: intro,
                      resumed: resumed,
                      onSubtitles: _subtitles,
                      onQuality: () => _quality(l10n),
                      onSpeed: () => _speed(l10n),
                      onFit: () => _fit(l10n),
                      onEpisodes: _episodes,
                      onBarKey: _barKey,
                      onBarOk: _barOk,
                    ),
                  ),
                ),
              ),
              if (watching)
                ListenableBuilder(
                  listenable: _scrub,
                  builder: (context, _) => _scrub.active
                      ? TvWatchingSeek(
                          state: state,
                          controller: controller,
                          scrub: _scrub,
                        )
                      : const SizedBox.shrink(),
                ),
              if (watching && upNext)
                TvUpNextCard(
                  order: 1,
                  next: next,
                  posterUrl: request.item.posterUrl,
                  upNext: state.upNext,
                  skips: state.skipsToNext,
                  autofocus: true,
                  onKey: _cardKey,
                  onPlayNow: controller.playNext,
                  onHide: controller.hideUpNext,
                )
              else if (watching && intro && state.introPinned)
                PositionedDirectional(
                  end: TvSpace.safeH,
                  bottom: tvAboveBar,
                  child: TvZone.row(
                    order: 1,
                    keyline: 0,
                    child: TvPlayerPill(
                      index: 0,
                      label: l10n.playerSkipIntro,
                      outline: true,
                      autofocus: true,
                      onKey: _watchingKey,
                      onSelect: controller.skipIntro,
                    ),
                  ),
                ),
              if (watching && resumed && !_scrub.active)
                PositionedDirectional(
                  start: TvSpace.safeH,
                  bottom: tvAboveBar,
                  child: TvResumedNote(from: state.resumedFrom!),
                ),
              if (busy)
                TvPlayerBusy(
                  label: phase == PlayerPhase.recovering
                      ? l10n.playerReconnecting
                      : null,
                ),
              if (failed)
                TvPlayerFailure(
                  error: state.error,
                  onRetry: controller.retry,
                  onBack: _leave,
                ),
              if (_note case final note?) TvPlayerNote(text: note),
            ],
          ),
        ),
      ),
    );
  }
}
