import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Offset, Rect, Size;

import '../diagnostics/event_log.dart';
import '../storage/preferences.dart';
import 'platform_info.dart';

/// Where the desktop window was, and how big (docs/DESKTOP.md §5.6). Sizes
/// and positions are logical pixels, as window_manager gives them on Linux
/// and Windows alike.
class WindowPlacement {
  const WindowPlacement({
    required this.size,
    this.position,
    this.maximized = false,
    this.inside = false,
  });

  /// The content's size: the window without its title bar and borders.
  /// When [maximized], the size it goes back to on un-maximising.
  final Size size;

  /// The frame's top-left corner. Null where it can't come back (Wayland).
  final Offset? position;
  final bool maximized;

  /// Whether the whole window was on one display when it was saved. Such a
  /// window is put back inside a display if it no longer fits where it was
  /// (the display's scale changed, or it went); one left partly off screen
  /// on purpose keeps its place (docs/DESKTOP.md §8.8).
  final bool inside;

  String encode() => jsonEncode({
    'w': size.width,
    'h': size.height,
    if (position case final p?) ...{'x': p.dx, 'y': p.dy},
    'max': maximized,
    if (inside) 'in': true,
  });

  /// Null for anything that isn't a placement this version wrote: the
  /// window then opens at its default.
  static WindowPlacement? decode(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map) return null;
      double? number(String key) => switch (json[key]) {
        final num n when n.isFinite => n.toDouble(),
        _ => null,
      };
      final w = number('w');
      final h = number('h');
      if (w == null || h == null || w <= 0 || h <= 0) return null;
      final x = number('x');
      final y = number('y');
      return WindowPlacement(
        size: Size(w, h),
        position: x == null || y == null ? null : Offset(x, y),
        maximized: json['max'] == true,
        inside: json['in'] == true,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is WindowPlacement &&
      other.size == size &&
      other.position == position &&
      other.maximized == maximized &&
      other.inside == inside;

  @override
  int get hashCode => Object.hash(size, position, maximized, inside);

  @override
  String toString() =>
      'WindowPlacement(${size.width.round()}×${size.height.round()}'
      '${position == null ? '' : ' at (${position!.dx.round()}, ${position!.dy.round()})'}'
      '${maximized ? ', maximised' : ''}${inside ? ', inside' : ''})';
}

/// What a window change was.
enum WindowChange {
  /// Moved, resized, maximised, restored, full screen on or off.
  changed,

  /// About to close: saved at once.
  closing,
}

/// The desktop window, as [WindowMemory] needs it. `full_screen.dart` has
/// the real one (window_manager); tests use a fake.
abstract interface class AppWindow {
  Size get contentSize;
  set contentSize(Size size);

  /// The frame's top-left corner.
  Offset get position;
  set position(Offset position);

  bool get isMaximized;
  void maximize();
  bool get isMinimized;
  bool get isFullScreen;

  set minimumSize(Size size);

  /// What the frame adds to the content (title bar and borders), where it
  /// is known: Windows. Zero elsewhere.
  Size get frameExtra;

  /// Centres the window on the main display.
  void center();

  /// Each display's work area (without panels and the taskbar), the main
  /// display first.
  List<Rect> get displays;

  /// Calls [onChange] on every change; the returned function stops it.
  void Function() listen(void Function(WindowChange change) onChange);
}

/// Remembers the desktop window's size, position and maximised state
/// between runs (docs/DESKTOP.md §5.6), in the app's [PreferenceStore].
///
/// [restore] runs before the first frame (the runners show the window on
/// it); [start] then saves each change, [debounce] after the last one, and
/// at once when the window closes. It never saves a full-screen or
/// minimised window, so the app never opens full screen, even when it was
/// closed from the player in full screen.
class WindowMemory {
  WindowMemory(
    this.window,
    this.store, {
    required this.positions,
    this.maximizes = true,
    this.debounce = const Duration(milliseconds: 400),
  });

  final AppWindow window;
  final PreferenceStore store;

  /// Whether a position can come back: X11 and Windows. Wayland doesn't let
  /// an app place its window; the compositor does.
  final bool positions;

  /// Whether the maximised state means anything: not on a tiling Wayland
  /// compositor (Hyprland, Sway, niri), which reports every window as
  /// maximised, tiled or floating (docs/DESKTOP.md §8.6). There the real
  /// size is saved, and the window is never maximised.
  final bool maximizes;
  final Duration debounce;

  /// About 800 × 560 dp (decision 7).
  static const minimumSize = Size(800, 560);

  /// The runners' first size (`linux/runner/my_application.cc`,
  /// `windows/runner/main.cpp`).
  static const defaultSize = Size(1280, 720);

  /// How much of the window's top edge (the title bar) must be on a display
  /// for its saved position to be used: enough to grab it.
  static const grab = Size(120, 32);

  WindowPlacement? _last;
  Offset? _wanted;
  Timer? _timer;
  void Function()? _stop;

  /// The saved placement, as last read or written.
  WindowPlacement? get last => _last;

  /// Sets the minimum size and puts the window back where it was.
  void restore() {
    window.minimumSize = minimumSize;
    final saved = WindowPlacement.decode(
      store.getString(PreferenceKeys.window),
    );
    if (saved == null) {
      // The runner's size, unless it doesn't fit (a small screen at a big
      // scale); Windows puts it at the corner, so centre it.
      final fitted = _fit(defaultSize, _main);
      if (fitted != defaultSize) window.contentSize = fitted;
      if (positions) window.center();
      return;
    }
    var fitted = _fit(saved.size);
    var position = positions ? saved.position : null;
    // What the window is now: a maximised one goes back to it later.
    final WindowPlacement placed;
    if (position != null && !_onADisplay(position, fitted)) {
      // That monitor is gone (or the position was garbage).
      logEvent('window', 'saved position is off every display: centred');
      final size = _fit(defaultSize, _main);
      placed = WindowPlacement(
        size: size,
        maximized: maximizes && saved.maximized,
      );
      window.contentSize = size;
      window.center();
    } else {
      if (position != null && saved.inside) {
        final (at, size) = _placeInside(position, fitted);
        if (at != position || size != fitted) {
          logEvent('window', 'no longer fits where it was: moved inside');
          position = at;
          fitted = size;
        }
      }
      placed = WindowPlacement(
        size: fitted,
        position: position,
        maximized: maximizes && saved.maximized,
        inside: saved.inside,
      );
      window.contentSize = fitted;
      if (position != null) {
        window.position = position;
        _wanted = position;
      }
    }
    _last = placed;
    if (placed.maximized) window.maximize();
    logEvent('window', 'restored $placed');
  }

  /// Once the window is on screen: moves it where [restore] asked, if it
  /// isn't there. GTK on X11 forgets a move asked for before the window
  /// maps (docs/DESKTOP.md §8.6); Windows keeps it, so this does nothing
  /// there. A maximised window is left where the system put it.
  void afterShown() {
    final wanted = _wanted;
    _wanted = null;
    if (wanted == null || window.isMaximized || window.isFullScreen) return;
    if ((window.position - wanted).distance <= 1) return;
    logEvent('window', 'moved back where it was after it showed');
    window.position = wanted;
  }

  /// Saves each change from now on.
  void start() {
    _stop ??= window.listen((change) {
      _timer?.cancel();
      if (change == WindowChange.closing) {
        save();
      } else {
        _timer = Timer(debounce, save);
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _stop?.call();
    _stop = null;
  }

  /// Saves the window as it is now, unless it is full screen or minimised.
  /// A maximised window keeps the size it had before, to go back to.
  void save() {
    _timer?.cancel();
    if (window.isFullScreen || window.isMinimized) return;
    final last = _last;
    final WindowPlacement now;
    if (maximizes && window.isMaximized) {
      now = WindowPlacement(
        size: last?.size ?? defaultSize,
        position: positions ? last?.position : null,
        maximized: true,
        inside: last?.inside ?? false,
      );
    } else {
      final size = window.contentSize;
      if (size.width <= 0 || size.height <= 0) return;
      final position = positions ? window.position : null;
      now = WindowPlacement(
        size: size,
        position: position,
        inside: position != null && _onOneDisplay(_frame(position, size)),
      );
    }
    if (now == last) return;
    _last = now;
    unawaited(store.setString(PreferenceKeys.window, now.encode()));
  }

  /// The main display, if any.
  Rect? get _main {
    final displays = window.displays;
    return displays.isEmpty ? null : displays.first;
  }

  /// [size], at least the minimum and, with its title bar and borders, at
  /// most the display [on] (by default the largest one).
  Size _fit(Size size, [Rect? on]) {
    var width = size.width;
    var height = size.height;
    final displays = window.displays;
    final room =
        on ??
        (displays.isEmpty
            ? null
            : displays.reduce(
                (a, b) => a.width * a.height >= b.width * b.height ? a : b,
              ));
    if (room != null) {
      final extra = window.frameExtra;
      width = width.clamp(0, room.width - extra.width).toDouble();
      height = height.clamp(0, room.height - extra.height).toDouble();
    }
    return Size(
      width < minimumSize.width ? minimumSize.width : width,
      height < minimumSize.height ? minimumSize.height : height,
    );
  }

  /// How far a frame may stick out of a display and still count as on it:
  /// Windows' frame includes invisible resize borders (7 dp at the sides
  /// and bottom), so a window snapped to an edge sticks out by that much.
  static const _slack = 12.0;

  /// The whole window, title bar and borders included, with its frame's
  /// top-left corner at [position].
  Rect _frame(Offset position, Size size) {
    final extra = window.frameExtra;
    return Rect.fromLTWH(
      position.dx,
      position.dy,
      size.width + extra.width,
      size.height + extra.height,
    );
  }

  /// Whether [frame] is wholly on one display.
  bool _onOneDisplay(Rect frame) {
    for (final d in window.displays) {
      final room = d.inflate(_slack);
      if (frame.left >= room.left &&
          frame.top >= room.top &&
          frame.right <= room.right &&
          frame.bottom <= room.bottom) {
        return true;
      }
    }
    return false;
  }

  /// [position] and [size], or, when the window no longer fits wholly on a
  /// display there, the display that holds most of its title bar: the size
  /// fitted to it, and the nearest place inside it.
  (Offset, Size) _placeInside(Offset position, Size size) {
    if (_onOneDisplay(_frame(position, size))) return (position, size);
    final top = Rect.fromLTWH(
      position.dx,
      position.dy,
      size.width + window.frameExtra.width,
      grab.height,
    );
    Rect? best;
    var bestArea = 0.0;
    for (final d in window.displays) {
      final seen = top.intersect(d);
      if (seen.width <= 0 || seen.height <= 0) continue;
      final area = seen.width * seen.height;
      if (area > bestArea) {
        bestArea = area;
        best = d;
      }
    }
    final d = best;
    if (d == null) return (position, size);
    final fitted = _fit(size, d);
    final frame = _frame(position, fitted);
    double along(double at, double length, double start, double end) =>
        length >= end - start ? start : at.clamp(start, end - length);
    return (
      Offset(
        along(position.dx, frame.width, d.left, d.right),
        along(position.dy, frame.height, d.top, d.bottom),
      ),
      fitted,
    );
  }

  /// Whether enough of the title bar at [position] is on some display.
  bool _onADisplay(Offset position, Size size) {
    final top = Rect.fromLTWH(
      position.dx,
      position.dy,
      size.width,
      grab.height,
    );
    for (final d in window.displays) {
      final seen = top.intersect(d);
      if (seen.width >= grab.width && seen.height >= grab.height) return true;
    }
    return false;
  }
}

/// Whether this Linux session's windows are Wayland ones: GDK's own choice,
/// from `GDK_BACKEND` and `WAYLAND_DISPLAY` ([env] is the environment).
bool onWayland(Map<String, String> env) {
  final backends = (env['GDK_BACKEND'] ?? '').split(',').map((b) => b.trim());
  for (final b in backends) {
    if (b == 'wayland') return true;
    if (b == 'x11') return false;
    if (b == '*' || b.isEmpty) break;
  }
  // GDK tries Wayland first when a compositor is there.
  return (env['WAYLAND_DISPLAY'] ?? '').isNotEmpty;
}

/// Whether the window's position can come back here (docs/DESKTOP.md
/// §5.6): on Windows and X11, not on Wayland. [env] is the environment.
bool windowPositionsComeBack(Map<String, String> env) =>
    !(isLinux && onWayland(env));

/// Whether this Linux session runs a tiling Wayland compositor, from the
/// sockets they announce ([env] is the environment): Hyprland, Sway and
/// niri tell every window it is maximised (docs/DESKTOP.md §8.6).
bool onTilingCompositor(Map<String, String> env) =>
    isLinux &&
    onWayland(env) &&
    [
      'HYPRLAND_INSTANCE_SIGNATURE',
      'SWAYSOCK',
      'NIRI_SOCKET',
    ].any((k) => (env[k] ?? '').isNotEmpty);
