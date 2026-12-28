import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/layout_key.dart';
import '../../core/platform/platform_info.dart';
import 'player_controller.dart';
import 'sync_hold.dart';

/// The keys of PLAYER.md §9.2, the same in both languages (including when
/// the OS keyboard layout is Arabic). Each but Esc, G and H
/// also counts as [onInput]: Sync ([onSync]) is judged without the controls
/// over the picture. [skipSeconds] is read at the press, so it's always what
/// Settings says now.
Map<ShortcutActivator, VoidCallback> playerShortcuts({
  required PlayerController controller,
  required int Function() skipSeconds,
  required VoidCallback onInput,
  required void Function(double delta) onVolume,
  required VoidCallback onMute,
  required VoidCallback onFullScreen,
  required void Function(int step) onSpeed,
  required void Function(Duration step) onSync,
  required VoidCallback onEscape,
}) {
  VoidCallback key(void Function() action) => () {
    onInput();
    action();
  };
  void seekBy(int seconds) =>
      unawaited(controller.seekBy(Duration(seconds: seconds)));
  void togglePlay() => unawaited(controller.togglePlay());
  return {
    const SingleActivator(LogicalKeyboardKey.space): key(togglePlay),
    const LayoutKey(LogicalKeyboardKey.keyK, PhysicalKeyboardKey.keyK): key(
      togglePlay,
    ),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): key(
      () => seekBy(-skipSeconds()),
    ),
    const SingleActivator(LogicalKeyboardKey.arrowRight): key(
      () => seekBy(skipSeconds()),
    ),
    const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): key(
      () => seekBy(-60),
    ),
    const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): key(
      () => seekBy(60),
    ),
    const SingleActivator(LogicalKeyboardKey.arrowUp): key(() => onVolume(5)),
    const SingleActivator(LogicalKeyboardKey.arrowDown): key(
      () => onVolume(-5),
    ),
    const LayoutKey(LogicalKeyboardKey.keyM, PhysicalKeyboardKey.keyM): key(
      onMute,
    ),
    if (isDesktop)
      const LayoutKey(LogicalKeyboardKey.keyF, PhysicalKeyboardKey.keyF): key(
        onFullScreen,
      ),
    const LayoutKey(LogicalKeyboardKey.keyC, PhysicalKeyboardKey.keyC): key(
      () => unawaited(controller.nextSubtitle()),
    ),
    // VLC's keys. The keyboard's own repeat makes a held key go faster.
    const LayoutKey(LogicalKeyboardKey.keyG, PhysicalKeyboardKey.keyG): () =>
        onSync(-SyncHold.step),
    const LayoutKey(LogicalKeyboardKey.keyH, PhysicalKeyboardKey.keyH): () =>
        onSync(SyncHold.step),
    const LayoutKey(
      LogicalKeyboardKey.bracketLeft,
      PhysicalKeyboardKey.bracketLeft,
    ): key(
      () => onSpeed(-1),
    ),
    const LayoutKey(
      LogicalKeyboardKey.bracketRight,
      PhysicalKeyboardKey.bracketRight,
    ): key(
      () => onSpeed(1),
    ),
    for (final (i, (logical, physical)) in _digits.indexed)
      LayoutKey(logical, physical): key(
        () => unawaited(controller.seekToTenth(i)),
      ),
    const LayoutKey(LogicalKeyboardKey.keyS, PhysicalKeyboardKey.keyS): key(
      () => unawaited(controller.skipIntro()),
    ),
    const LayoutKey(LogicalKeyboardKey.keyN, PhysicalKeyboardKey.keyN): key(
      () => unawaited(controller.playNext()),
    ),
    const SingleActivator(LogicalKeyboardKey.escape): onEscape,
  };
}

const _digits = [
  (LogicalKeyboardKey.digit0, PhysicalKeyboardKey.digit0),
  (LogicalKeyboardKey.digit1, PhysicalKeyboardKey.digit1),
  (LogicalKeyboardKey.digit2, PhysicalKeyboardKey.digit2),
  (LogicalKeyboardKey.digit3, PhysicalKeyboardKey.digit3),
  (LogicalKeyboardKey.digit4, PhysicalKeyboardKey.digit4),
  (LogicalKeyboardKey.digit5, PhysicalKeyboardKey.digit5),
  (LogicalKeyboardKey.digit6, PhysicalKeyboardKey.digit6),
  (LogicalKeyboardKey.digit7, PhysicalKeyboardKey.digit7),
  (LogicalKeyboardKey.digit8, PhysicalKeyboardKey.digit8),
  (LogicalKeyboardKey.digit9, PhysicalKeyboardKey.digit9),
];
