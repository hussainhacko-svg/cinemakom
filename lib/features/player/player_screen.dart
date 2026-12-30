import 'dart:async';

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/marquee_colors.dart';
import '../../core/platform/full_screen.dart';
import '../../core/platform/orientation.dart';
import '../../core/platform/platform_info.dart';
import '../../core/storage/preferences.dart';
import '../../data/models/playback_models.dart';
import '../../data/models/playback_request.dart';
import 'player_controller.dart';
import 'player_keys.dart';
import 'player_labels.dart';
import 'player_session.dart';
import 'player_state.dart';
import 'widgets/chip_menus.dart';
import 'up_next.dart';
import 'widgets/controls_overlay.dart';
import 'widgets/episodes_panel.dart';
import 'widgets/gesture_layer.dart';
import 'widgets/player_menus.dart';
import 'widgets/player_notices.dart';
import 'widgets/skip_intro_button.dart';
import 'widgets/subtitle_layer.dart';
import 'widgets/up_next_card.dart';

/// The full-screen player (docs/PLAYER.md §8). It owns what only the screen
/// knows about: whether the controls show, the menus, orientation, the
/// wakelock. Playback itself is [PlayerController].
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with PlayerSession {
  static const _hideAfter = Duration(seconds: 3);
  static const _toastFor = Duration(milliseconds: 1200);

  bool _visible = true;
  bool _menuOpen = false;
  bool _scrubbing = false;

  /// The controls lock (phones): touches do nothing but show [PlayerUnlock].
  bool _locked = false;
  bool _unlockShown = false;
  Timer? _unlockTimer;

  /// Desktop full screen, and whether the window was already full screen
  /// when the player opened (it's left that way on exit).
  late final FullScreen _window;
  late final bool _wasFullScreen;
  bool _fullScreen = false;

  /// The last click on the video, to spot a double click.
  DateTime? _lastClick;
  Timer? _hideTimer;
  Timer? _toastTimer;

  /// A note that waits for "Resuming from" to go (they'd share a place).
  String? _pendingNote;

  /// What [_syncVideoAlone] last asked for, and its wait for the fade.
  bool _videoAlone = true;
  Timer? _aloneTimer;

  /// A short note in the middle of the screen ("Fill" after the fit chip).
  ({IconData icon, String label})? _toast;

  /// The browsing orientation to return to (Settings can't change while
  /// the player is open).
  late final ScreenRotation _rotation;

  @override
  PlaybackRequest get request => widget.request;

  @override
  void initState() {
    super.initState();
    _window = ref.read(fullScreenProvider);
    _wasFullScreen = isDesktop && _window.isOn;
    _fullScreen = _wasFullScreen;
    _rotation = ref.read(settingsProvider).screenRotation;
    if (isMobile) {
      // Either landscape side; Android only flips between them when
      // the device's auto-rotate allows it.
      setPlayerOrientation();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  @override
  void dispose() {
    if (_fullScreen != _wasFullScreen) _window.set(_wasFullScreen);
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _aloneTimer?.cancel();
    _unlockTimer?.cancel();
    if (isMobile) {
      setBrowseOrientation(_rotation);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Controls visibility (PLAYER.md §8)

  /// Tells the engine whether anything is drawn over the video
  /// ([PlayerEngine.setVideoAlone]; on Linux the UI gets 60 fps only while
  /// something is). Going alone waits for the controls' fade-out, so the
  /// fade runs at the full rate; anything appearing is passed on at once.
  void _syncVideoAlone(bool alone) {
    if (alone == _videoAlone) return;
    _videoAlone = alone;
    _aloneTimer?.cancel();
    final engine = controller.engine;
    if (!alone) {
      unawaited(engine.setVideoAlone(false));
      return;
    }
    _aloneTimer = Timer(controlsFade + const Duration(milliseconds: 100), () {
      if (mounted && _videoAlone) unawaited(engine.setVideoAlone(true));
    });
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!playerState.playing || _menuOpen || _scrubbing) return;
    _hideTimer = Timer(_hideAfter, () {
      if (mounted && playerState.playing && !_menuOpen && !_scrubbing) {
        setState(() => _visible = false);
      }
    });
  }

  /// A tap, a key or the mouse: someone is watching (PLAYER.md §7.7).
  void _input() {
    controller.noteActivity();
    _show();
  }

  /// A tap on the video: hides the controls (paused too), or brings them back.
  void _toggle() {
    controller.noteActivity();
    if (_visible) {
      _hide();
    } else {
      _show();
    }
  }

  void _hide() {
    _hideTimer?.cancel();
    if (_visible) setState(() => _visible = false);
  }

  /// Opens a menu; the controls stay up while it's open. Closing it without
  /// a pick (a tap on the video, back, a swipe down) hides them too.
  Future<T?> _menu<T>(
    Rect anchor,
    WidgetBuilder builder, {
    double width = 340,
  }) => _open(
    () => showPlayerMenu<T>(
      context,
      anchor: anchor,
      builder: builder,
      width: width,
    ),
  );

  /// Keeps the controls up while [show]'s menu or panel is open.
  Future<T?> _open<T>(Future<T?> Function() show) async {
    controller.noteActivity();
    _menuOpen = true;
    _show();
    final picked = await show();
    _menuOpen = false;
    if (!mounted) return picked;
    if (picked == null) {
      _hide();
    } else {
      _scheduleHide();
    }
    return picked;
  }

  void _back() {
    if (context.canPop()) context.pop();
  }

  // ---------------------------------------------------------------------------
  // Desktop: full screen, mouse, keys (PLAYER.md §9.2)

  void _toggleFullScreen() {
    final on = !_fullScreen;
    _window.set(on);
    setState(() => _fullScreen = on);
    _show();
  }

  /// Esc: out of full screen first, then out of the player.
  void _escape() => _fullScreen ? _toggleFullScreen() : _back();

  /// A click on the video plays or pauses at once. A double click is two
  /// clicks, so playback comes back as it was, and the window goes full
  /// screen.
  void _click() {
    _input();
    final now = DateTime.now();
    final last = _lastClick;
    _lastClick = now;
    unawaited(controller.togglePlay());
    if (last != null && now.difference(last) < kDoubleTapTimeout) {
      _lastClick = null;
      _toggleFullScreen();
    }
  }

  Future<void> _volumeBy(double delta) async {
    await controller.changeVolume(delta);
    _showVolume();
  }

  Future<void> _toggleMute() async {
    await controller.toggleMute();
    _showVolume();
  }

  void _showVolume() {
    if (!mounted) return;
    final s = playerState;
    final silent = s.muted || s.volume == 0;
    _showToast(
      silent ? Icons.volume_off_outlined : Icons.volume_up_outlined,
      s.muted
          ? AppLocalizations.of(context).playerMuted
          : '${s.volume.round()}%',
    );
  }

  /// [ and ]: one step through the speed menu's choices.
  Future<void> _speedStep(int step) async {
    final i = playerSpeeds.indexOf(playerState.speed);
    final next =
        playerSpeeds[((i < 0 ? 2 : i) + step).clamp(
          0,
          playerSpeeds.length - 1,
        )];
    await controller.setSpeed(next);
    _showToast(Icons.speed, speedLabel(next));
  }

  /// G and H: Sync without the menu, and without the controls, which would
  /// cover the picture and move the lines being timed.
  void _syncBy(Duration step) {
    controller.noteActivity();
    if (playerState.subtitle.isOff) return;
    unawaited(controller.nudgeSubtitleDelay(step));
    _showToast(
      Icons.subtitles_outlined,
      AppLocalizations.of(context)
          .playerSyncSeconds(delayLabel(playerState.subtitleDelay)),
    );
  }

  // ---------------------------------------------------------------------------
  // Controls lock (PLAYER.md §9.1)

  void _lock() {
    _hideTimer?.cancel();
    setState(() {
      _locked = true;
      _visible = false;
    });
    _showUnlock();
  }

  /// A tap while locked: the unlock button, for 3 s.
  void _showUnlock() {
    _unlockTimer?.cancel();
    setState(() => _unlockShown = true);
    _unlockTimer = Timer(_hideAfter, () {
      if (mounted) setState(() => _unlockShown = false);
    });
  }

  void _unlock() {
    if (!_locked) return;
    _unlockTimer?.cancel();
    setState(() {
      _locked = false;
      _unlockShown = false;
    });
    _show();
  }

  Future<void> _episodesPanel() async {
    final picked = await _open(
      () => showEpisodesPanel(
        context,
        seriesId: request.item.seriesId,
        current: playerState.episode,
      ),
    );
    if (picked != null && picked.id != playerState.videoId) {
      await controller.playEpisode(picked);
    }
  }

  void _showToast(IconData icon, String label) {
    _toastTimer?.cancel();
    setState(() => _toast = (icon: icon, label: label));
    _toastTimer = Timer(_toastFor, () {
      if (mounted) setState(() => _toast = null);
    });
  }

  // ---------------------------------------------------------------------------
  // Menus (PLAYER.md §8)

  void _subtitleMenu(Rect anchor) => _menu<bool>(
    anchor,
    (_) => SubtitleMenu(request: request),
    width: SubtitleMenu.popoverWidth,
  );

  Future<void> _qualityMenu(Rect anchor) async {
    if (playerState.quality == null) return;
    final picked = await _menu<VideoSource>(
      anchor,
      (_) => QualityMenu(state: playerState),
    );
    if (picked != null) await controller.selectQuality(picked);
  }

  Future<void> _speedMenu(Rect anchor) async {
    final picked = await _menu<double>(
      anchor,
      (_) => SpeedMenu(state: playerState),
    );
    if (picked != null) await controller.setSpeed(picked);
  }

  Future<void> _fitMenu(Rect anchor) async {
    final picked = await _menu<VideoFit>(
      anchor,
      (_) => FitMenu(state: playerState),
    );
    if (picked != null) controller.setFit(picked);
  }

  void _cycleFit(AppLocalizations l10n) {
    final fit = controller.cycleFit();
    _showToast(fitIcon(fit), fitLabel(l10n, fit));
    _show();
  }

  /// Narrow screens: one menu with each chip and its value; a pick opens
  /// that chip's menu in the same place.
  Future<void> _moreMenu(Rect anchor) async {
    final state = playerState;
    final picked = await _menu<ChipMenu>(anchor, (_) => MoreMenu(state: state));
    if (!mounted || picked == null) return;
    switch (picked) {
      case ChipMenu.subtitles:
        _subtitleMenu(anchor);
      case ChipMenu.quality:
        await _qualityMenu(anchor);
      case ChipMenu.speed:
        await _speedMenu(anchor);
      case ChipMenu.fit:
        await _fitMenu(anchor);
    }
  }

  // ---------------------------------------------------------------------------

  /// A short note (a lower quality, subtitles that failed), above the seek
  /// bar: the app's floating snackbar sits on it otherwise. "Resuming from"
  /// sits there too for its few seconds, so the note waits for it: stacked,
  /// the two covered the play button on a phone held sideways.
  @override
  void showNote(String text) {
    if (playerState.resumedFrom != null) {
      _pendingNote = text;
      return;
    }
    final side = ControlsOverlay.gutterFor(MediaQuery.sizeOf(context).width);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        // Resolved here: SnackBar takes a directional margin as
        // left-to-right in Arabic too.
        margin: EdgeInsetsDirectional.fromSTEB(
          side,
          0,
          // An intro often starts with the video, as the note about missing
          // subtitles does.
          SkipIntroButton.roomFor(context),
          ControlsOverlay.noteClearance(context),
        ).resolve(Directionality.of(context)),
      ),
    );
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
        // "Still watching?" needs an answer.
        if (upNext == UpNext.stillWatching) _unlock();
      })
      // A new episode: the last one's note is no news (before the
      // next listener: a new episode also clears resumedFrom).
      ..listen(provider.select((s) => s.videoId), (_, _) => _pendingNote = null)
      ..listen(provider.select((s) => s.resumedFrom), (_, from) {
        if (from != null) return;
        final note = _pendingNote;
        _pendingNote = null;
        if (note != null) showNote(note);
      })
      ..listen(provider.select((s) => s.phase), (_, phase) {
        if (phase == PlayerPhase.failed || phase == PlayerPhase.ended) {
          // Try again and the end need the controls.
          _unlock();
          _show();
        }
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
    final toast = _toast;
    _listen(l10n);

    final phase = state.phase;
    final busy =
        phase == PlayerPhase.loading ||
        phase == PlayerPhase.recovering ||
        (showBuffering && state.buffering);
    final failed = phase == PlayerPhase.failed;
    _syncVideoAlone(
      !_visible &&
          !_menuOpen &&
          !_scrubbing &&
          toast == null &&
          !busy &&
          !failed &&
          state.resumedFrom == null &&
          state.upNext == UpNext.none &&
          !(state.intro != null && state.introPinned) &&
          !(_locked && _unlockShown),
    );

    // Back unlocks first.
    return PopScope(
      canPop: !_locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _unlock();
      },
      child: Scaffold(
        // The video under the app shows through (PlayerEngine.videoUnderApp).
        backgroundColor: controller.engine.videoUnderApp
            ? const Color(0x00000000)
            : context.palette.screen,
        body: CallbackShortcuts(
          bindings: playerShortcuts(
            controller: controller,
            skipSeconds: () => ref.read(settingsProvider).skipStep.seconds,
            onInput: _input,
            onVolume: _volumeBy,
            onMute: _toggleMute,
            onFullScreen: _toggleFullScreen,
            onSpeed: _speedStep,
            onSync: _syncBy,
            onEscape: _escape,
          ),
          child: Focus(
            autofocus: true,
            child: MouseRegion(
              cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
              onHover: (_) => _input(),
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
                    lifted: _visible,
                    liftedWithin: ControlsOverlay.subtitleRoom(context),
                    scale: subtitleScale,
                    direction: state.subtitleDirection.forced,
                    background: subtitleBackground,
                    position: subtitlePosition,
                    aspectRatio: state.fit == VideoFit.fit
                        ? state.aspectRatio
                        : null,
                  ),
                  // Wraps the controls: the scrim takes every hit, so a tap
                  // detector under it would never fire. Buttons inside still
                  // win their own taps. Phones get the touch gestures.
                  _gestures(
                    l10n,
                    state,
                    IgnorePointer(
                      ignoring: !_visible || _locked,
                      child: AnimatedOpacity(
                        opacity: _visible && !_locked ? 1 : 0,
                        duration: controlsFade,
                        curve: Curves.easeOut,
                        child: ControlsOverlay(
                          state: state,
                          controller: controller,
                          busy: busy || failed,
                          hidden: !_visible || _locked,
                          onBack: _back,
                          onSubtitles: _subtitleMenu,
                          onQuality: _qualityMenu,
                          onSpeed: _speedMenu,
                          onFit: () => _cycleFit(l10n),
                          onMore: _moreMenu,
                          onEpisodes: request.isSeries ? _episodesPanel : null,
                          trailing: [
                            if (isMobile)
                              PlayerChipIcon(
                                icon: Icons.lock_outline,
                                tooltip: l10n.playerLock,
                                onPressed: _lock,
                              ),
                            if (isDesktop)
                              PlayerChipIcon(
                                icon: _fullScreen
                                    ? Icons.fullscreen_exit
                                    : Icons.fullscreen,
                                tooltip: _fullScreen
                                    ? l10n.playerExitFullScreen
                                    : l10n.playerFullScreen,
                                onPressed: _toggleFullScreen,
                              ),
                          ],
                          onScrub: (at) {
                            _scrubbing = at != null;
                            if (_scrubbing) {
                              _hideTimer?.cancel();
                            } else {
                              _scheduleHide();
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  if (busy && !failed)
                    IgnorePointer(
                      child: PlayerBusy(
                        label: phase == PlayerPhase.recovering
                            ? l10n.playerReconnecting
                            : null,
                      ),
                    ),
                  if (failed)
                    PlayerFailureView(
                      error: state.error,
                      onRetry: controller.retry,
                      onBack: _back,
                    ),
                  if (state.resumedFrom case final from?
                      when phase == PlayerPhase.ready && !_locked)
                    PlayerResumedNote(
                      from: from,
                      onStartOver: controller.startOver,
                    ),
                  if (state.nextEpisode case final next?
                      when state.upNext != UpNext.none && !failed && !_locked)
                    UpNextCard(
                      next: next,
                      posterUrl: request.item.posterUrl,
                      upNext: state.upNext,
                      skips: state.skipsToNext,
                      onPlayNow: controller.playNext,
                      onHide: controller.hideUpNext,
                    )
                  else if (state.intro != null &&
                      phase == PlayerPhase.ready &&
                      !failed &&
                      !_locked)
                    SkipIntroButton(
                      visible: state.introPinned || _visible,
                      onPressed: () {
                        controller.noteActivity();
                        controller.skipIntro();
                      },
                    ),
                  if (toast != null && !busy && !failed)
                    IgnorePointer(
                      child: PlayerToast(icon: toast.icon, label: toast.label),
                    ),
                  if (_locked && _unlockShown) PlayerUnlock(onPressed: _unlock),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Phones: taps, double taps and swipes over the controls.
  /// Desktop: a tap shows or hides them (mouse and keys come in M8).
  Widget _gestures(AppLocalizations l10n, PlayerState state, Widget controls) =>
      isMobile
      ? GestureLayer(
          controller: controller,
          state: state,
          locked: _locked,
          seekStep: ref.watch(
            settingsProvider.select((s) => s.skipStep.duration),
          ),
          onTap: _toggle,
          onLockedTap: _showUnlock,
          child: controls,
        )
      : Listener(
          // The scroll wheel sets the volume.
          onPointerSignal: (e) {
            if (e is PointerScrollEvent && e.scrollDelta.dy != 0) {
              unawaited(_volumeBy(e.scrollDelta.dy < 0 ? 5 : -5));
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _click,
            child: controls,
          ),
        );
}
