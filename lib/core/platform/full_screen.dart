import 'dart:async';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'platform_info.dart';
import 'window_memory.dart';

/// The desktop window's full screen (PLAYER.md §9.2), size and placement
/// (docs/DESKTOP.md §5.6), through window_manager's native API. The only
/// file that imports it. Tests override [fullScreenProvider] with a fake,
/// and drive [WindowMemory] with a fake [AppWindow].
abstract interface class FullScreen {
  bool get isOn;

  /// Turning it off gives the window back its previous size.
  void set(bool on);
}

final fullScreenProvider = Provider<FullScreen>((ref) => _WindowFullScreen());

class _WindowFullScreen implements FullScreen {
  Window? get _window {
    try {
      return WindowManager.instance.getCurrent();
    } on Object {
      // No native window library here (a phone, tests).
      return null;
    }
  }

  @override
  bool get isOn {
    try {
      return _window?.isFullScreen ?? false;
    } on Object {
      return false;
    }
  }

  @override
  void set(bool on) {
    void apply() {
      try {
        _window?.isFullScreen = on;
      } on Object {
        // Nothing to do.
      }
    }

    // On Windows, toggling full screen calls Win32 SetWindowPos synchronously,
    // which dispatches WM_SIZE and pumps a nested Flutter frame. Doing that
    // inside handleDrawFrame (e.g. PlayerScreen.dispose) clears the outer
    // frame's timestamp and throws on post-frame callbacks.
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      Timer.run(apply);
    } else {
      apply();
    }
  }
}

/// Sizes the desktop window's content to [size] (logical pixels) and centres
/// it. Used for the TV UI on Linux, which is drawn at 960 × 540 like a TV
/// (docs/TV.md §6.1). Does nothing where there's no native window.
void setWindowContentSize(Size size) {
  try {
    WindowManager.instance.getCurrent()
      ?..contentSize = size.toNative()
      ..center();
  } on Object {
    // No native window library here (a phone, tests).
  }
}

/// The app's window for [WindowMemory], or null where there's no native
/// window library (a phone, tests).
AppWindow? currentAppWindow() {
  try {
    final window = WindowManager.instance.getCurrent();
    return window == null ? null : _NativeAppWindow(window);
  } on Object {
    return null;
  }
}

class _NativeAppWindow implements AppWindow {
  _NativeAppWindow(this._window);

  final Window _window;

  @override
  Size get contentSize => _window.contentSize.toSize();

  @override
  set contentSize(Size size) => _window.contentSize = size.toNative();

  @override
  Offset get position => _window.position.toOffset();

  @override
  set position(Offset position) => _window.position = position.toNative();

  @override
  bool get isMaximized => _window.isMaximized;

  @override
  void maximize() => _window.maximize();

  @override
  bool get isMinimized => _window.isMinimized;

  @override
  bool get isFullScreen => _window.isFullScreen;

  /// The title bar and borders: the frame's size minus the content's, on
  /// Windows (window_manager's frame there is GetWindowRect's, invisible
  /// resize borders included). Zero on Linux, where GTK's frame size isn't
  /// one (client-side decorations draw shadows into it).
  @override
  Size get frameExtra {
    if (!isWindows) return Size.zero;
    final outer = _window.size.toSize();
    final inner = _window.contentSize.toSize();
    final extra = Size(outer.width - inner.width, outer.height - inner.height);
    return extra.width >= 0 && extra.height >= 0 ? extra : Size.zero;
  }

  /// [size] is the content's minimum, as GTK takes it. Windows applies a
  /// minimum to the whole frame (title bar and borders too), so there the
  /// frame's extra size is added, or the content stops 16 × 39 short
  /// (docs/DESKTOP.md §8.8).
  @override
  set minimumSize(Size size) {
    final extra = frameExtra;
    _window.minimumSize = Size(
      size.width + extra.width,
      size.height + extra.height,
    ).toNative();
  }

  @override
  void center() => _window.center();

  @override
  List<Rect> get displays {
    try {
      // The main display first (AppWindow.displays).
      final all = DisplayManager.instance.getAll().toList()
        ..sort((a, b) => (b.isPrimary ? 1 : 0) - (a.isPrimary ? 1 : 0));
      return [for (final d in all) d.workArea.toRect()];
    } on Object {
      return const [];
    }
  }

  @override
  void Function() listen(void Function(WindowChange change) onChange) {
    final id = _window.addListener((event) {
      switch (event) {
        case WindowCloseRequestedEvent():
          onChange(WindowChange.closing);
        case WindowMovedEvent() ||
            WindowResizedEvent() ||
            WindowMaximizedEvent() ||
            WindowRestoredEvent() ||
            WindowEnteredFullScreenEvent() ||
            WindowExitedFullScreenEvent():
          onChange(WindowChange.changed);
        default:
          break;
      }
    });
    return () => _window.removeListener(id);
  }
}
