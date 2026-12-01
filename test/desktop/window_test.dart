// The desktop window (docs/DESKTOP.md §5.6, K5): a minimum size, and its
// size, position and maximised state remembered between runs, through the
// app's preference store. Each test runs as Linux and Windows.

import 'dart:convert';
import 'dart:ui' show Offset, Rect, Size;

import 'package:cinemakom/core/platform/window_memory.dart';
import 'package:cinemakom/core/storage/preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

bool get _windows => defaultTargetPlatform == TargetPlatform.windows;

/// Two side-by-side displays: 1920 × 1080 (a 40 dp panel at the bottom)
/// and 1280 × 1024 to its right.
const _displays = [
  Rect.fromLTWH(0, 0, 1920, 1040),
  Rect.fromLTWH(1920, 0, 1280, 1024),
];

class _FakeWindow implements AppWindow {
  _FakeWindow({
    this.forgetsEarlyMoves = false,
    this.displays = _displays,
    this.frameExtra = Size.zero,
  });

  /// GTK on X11: a move asked for before the window maps is lost, and the
  /// window shows at (0, 0) (docs/DESKTOP.md §8.6).
  final bool forgetsEarlyMoves;
  bool shown = false;

  @override
  final List<Rect> displays;

  @override
  final Size frameExtra;

  @override
  Size contentSize = WindowMemory.defaultSize;
  @override
  bool isMaximized = false;
  @override
  bool isMinimized = false;
  @override
  bool isFullScreen = false;
  Size? minimum;
  int centred = 0;
  int moved = 0;
  void Function(WindowChange)? listener;

  @override
  set position(Offset p) {
    positionSets++;
    _position = shown || !forgetsEarlyMoves ? p : Offset.zero;
  }

  int positionSets = 0;
  @override
  Offset get position => _position;
  Offset _position = const Offset(10, 10);

  @override
  set minimumSize(Size size) => minimum = size;

  @override
  void maximize() => isMaximized = true;

  @override
  void center() {
    centred++;
    _position = Offset(
      (displays.first.width - contentSize.width) / 2,
      (displays.first.height - contentSize.height) / 2,
    );
  }

  @override
  void Function() listen(void Function(WindowChange) onChange) {
    listener = onChange;
    return () => listener = null;
  }

  /// The user moves or resizes it.
  void change({Size? size, Offset? at, bool? maximized, bool? full}) {
    if (size != null) contentSize = size;
    if (at != null) {
      _position = at;
      moved++;
    }
    if (maximized != null) isMaximized = maximized;
    if (full != null) isFullScreen = full;
    listener?.call(WindowChange.changed);
  }
}

/// Where the window's position can come back in this test: Windows, and
/// Linux on X11.
bool _positions({required bool wayland}) => windowPositionsComeBack(
  wayland ? const {'WAYLAND_DISPLAY': 'wayland-0'} : const {'DISPLAY': ':0'},
);

WindowMemory _memory(
  _FakeWindow window,
  PreferenceStore store, {
  bool wayland = false,
}) => WindowMemory(window, store, positions: _positions(wayland: wayland));

WindowPlacement? _saved(PreferenceStore store) =>
    WindowPlacement.decode(store.getString(PreferenceKeys.window));

MemoryPreferenceStore _storeWith(WindowPlacement p) =>
    MemoryPreferenceStore({PreferenceKeys.window: p.encode()});

void main() {
  testWidgets('the minimum size is about 800 × 560', (tester) async {
    final window = _FakeWindow();
    _memory(window, MemoryPreferenceStore()).restore();
    expect(window.minimum, const Size(800, 560));
  }, variant: _desktop);

  testWidgets('a first run keeps the default size, centred where it can be', (
    tester,
  ) async {
    for (final wayland in [false, true]) {
      final window = _FakeWindow();
      _memory(window, MemoryPreferenceStore(), wayland: wayland).restore();
      expect(window.contentSize, const Size(1280, 720));
      // Wayland only counts on Linux: Windows always places its window.
      final placed = _windows || !wayland;
      expect(window.centred, placed ? 1 : 0, reason: 'wayland: $wayland');
      expect(window.isMaximized, isFalse);
    }
  }, variant: _desktop);

  testWidgets('size and position come back on X11 and Windows', (tester) async {
    final store = _storeWith(
      const WindowPlacement(size: Size(1500, 900), position: Offset(2000, 50)),
    );
    final window = _FakeWindow();
    _memory(window, store).restore();
    expect(window.contentSize, const Size(1500, 900));
    expect(window.position, const Offset(2000, 50));
    expect(window.centred, 0);
    expect(window.isMaximized, isFalse);
  }, variant: _desktop);

  testWidgets('on X11 the window is moved back once it shows', (tester) async {
    const at = Offset(400, 200);
    final store = _storeWith(
      const WindowPlacement(size: Size(1000, 700), position: at),
    );
    final window = _FakeWindow(forgetsEarlyMoves: true);
    final memory = _memory(window, store)..restore();
    expect(window.position, Offset.zero, reason: 'the early move is lost');
    window.shown = true;
    memory.afterShown();
    expect(window.position, at);

    // Only once: a move after that is the user's.
    window.change(at: const Offset(30, 30));
    memory.afterShown();
    expect(window.position, const Offset(30, 30));

    // Where the early move holds (Windows), nothing moves it again.
    final kept = _FakeWindow();
    final again = _memory(kept, store)..restore();
    kept.shown = true;
    final sets = kept.positionSets;
    again.afterShown();
    expect(kept.positionSets, sets);
    expect(kept.position, at);
  }, variant: _desktop);

  testWidgets('a maximised window is not moved once it shows', (tester) async {
    final store = _storeWith(
      const WindowPlacement(
        size: Size(1000, 700),
        position: Offset(400, 200),
        maximized: true,
      ),
    );
    final window = _FakeWindow(forgetsEarlyMoves: true);
    final memory = _memory(window, store)..restore();
    window.shown = true;
    memory.afterShown();
    expect(window.position, Offset.zero);
  }, variant: _desktop);

  testWidgets('on Wayland only the size and maximised state come back', (
    tester,
  ) async {
    final store = _storeWith(
      const WindowPlacement(
        size: Size(1500, 900),
        position: Offset(300, 50),
        maximized: true,
      ),
    );
    final window = _FakeWindow();
    final memory = _memory(window, store, wayland: true)..restore();
    expect(window.contentSize, const Size(1500, 900));
    expect(window.isMaximized, isTrue);
    if (_windows) {
      expect(window.position, const Offset(300, 50));
    } else {
      // The compositor places it: the app doesn't try.
      expect(window.moved, 0);
      expect(window.position, const Offset(10, 10));
      expect(window.centred, 0);
      // And what it saves has no position either.
      window.change(maximized: false, size: const Size(1000, 700));
      memory.save();
      expect(_saved(store)!.position, isNull);
    }
  }, variant: _desktop);

  testWidgets('a maximised window comes back maximised, with its size to '
      'go back to', (tester) async {
    final store = _storeWith(
      const WindowPlacement(
        size: Size(1100, 700),
        position: Offset(100, 80),
        maximized: true,
      ),
    );
    final window = _FakeWindow();
    _memory(window, store).restore();
    expect(window.isMaximized, isTrue);
    expect(window.contentSize, const Size(1100, 700));
    expect(window.position, const Offset(100, 80));
  }, variant: _desktop);

  testWidgets('a position off every display opens centred at the default '
      'size', (tester) async {
    for (final gone in [
      const Offset(3300, 100), // right of both displays: a monitor unplugged
      const Offset(-1600, 100), // left of the first one
      const Offset(100, -60), // the title bar above the top
      const Offset(-1330, 100), // only 70 dp of the title bar showing
      const Offset(500, 1030), // the title bar below the first one's work area
    ]) {
      final store = _storeWith(
        WindowPlacement(size: const Size(1400, 800), position: gone),
      );
      final window = _FakeWindow();
      _memory(window, store).restore();
      expect(window.contentSize, const Size(1280, 720), reason: '$gone');
      expect(window.centred, 1, reason: '$gone');
    }
  }, variant: _desktop);

  testWidgets('after opening centred, maximising saves no off-screen '
      'position', (tester) async {
    final store = _storeWith(
      const WindowPlacement(size: Size(1400, 800), position: Offset(6000, 100)),
    );
    final window = _FakeWindow();
    _memory(window, store)
      ..restore()
      ..start();
    window.change(maximized: true, size: const Size(1920, 1000));
    await tester.pump(const Duration(seconds: 1));
    final saved = _saved(store)!;
    expect(saved.maximized, isTrue);
    expect(saved.size, const Size(1280, 720));
    expect(saved.position, isNull);
  }, variant: _desktop);

  testWidgets('a too big window, maximised, goes back to the fitted size', (
    tester,
  ) async {
    final store = _storeWith(
      const WindowPlacement(size: Size(5000, 3000), position: Offset.zero),
    );
    final window = _FakeWindow();
    _memory(window, store)
      ..restore()
      ..start();
    window.change(maximized: true, size: const Size(1920, 1000));
    await tester.pump(const Duration(seconds: 1));
    expect(_saved(store)!.size, const Size(1920, 1040));
  }, variant: _desktop);

  testWidgets('a window partly off a display keeps its place while its title '
      'bar can be grabbed', (tester) async {
    for (final kept in [
      const Offset(-1000, 300), // 400 dp of it on the first display
      const Offset(1700, 300), // across both displays
      const Offset(3000, 900), // 200 × 124 dp on the second one
    ]) {
      final store = _storeWith(
        WindowPlacement(size: const Size(1400, 800), position: kept),
      );
      final window = _FakeWindow();
      _memory(window, store).restore();
      expect(window.position, kept);
      expect(window.contentSize, const Size(1400, 800), reason: '$kept');
      expect(window.centred, 0);
    }
  }, variant: _desktop);

  // The main display at 150 %: 1920 × 1080 is 1280 × 720 dp, with Windows'
  // title bar and borders around the content (docs/DESKTOP.md §8.8).
  // The owner's two monitors at 150 %: a bigger one (2560 × 1440) on the left.
  const scaled = [
    Rect.fromLTWH(0, 0, 1280, 720),
    Rect.fromLTWH(-1707, -116, 1707, 960),
  ];
  const frame = Size(15, 37);

  testWidgets('a window saved wholly on a display that no longer fits there '
      '(a bigger scale) is moved inside it', (tester) async {
    // Saved at 100 %: 1280 × 720 dp of content, centred on 1920 × 1080.
    final store = _storeWith(
      const WindowPlacement(
        size: Size(1280, 720),
        position: Offset(312, 160),
        inside: true,
      ),
    );
    final window = _FakeWindow(displays: scaled, frameExtra: frame);
    _memory(window, store).restore();
    // The content shrinks so the frame fits, and the frame is on screen.
    expect(window.contentSize, const Size(1265, 683));
    expect(window.position, Offset.zero);
    expect(window.centred, 0);

    // Only as far as it must: a smaller window keeps as much of its place.
    final small = _FakeWindow(displays: scaled, frameExtra: frame);
    _memory(
      small,
      _storeWith(
        const WindowPlacement(
          size: Size(900, 600),
          position: Offset(500, 100),
          inside: true,
        ),
      ),
    ).restore();
    expect(small.contentSize, const Size(900, 600));
    expect(small.position, const Offset(1280 - 915, 720 - 637));
  }, variant: _desktop);

  testWidgets('a window left partly off screen keeps its place', (
    tester,
  ) async {
    // Saved partly off screen, or by a version before "inside".
    for (final p in [
      const WindowPlacement(size: Size(1000, 600), position: Offset(800, 300)),
      const WindowPlacement(size: Size(1000, 600), position: Offset(-500, 50)),
    ]) {
      final window = _FakeWindow(displays: scaled, frameExtra: frame);
      _memory(window, _storeWith(p)).restore();
      expect(window.position, p.position, reason: '$p');
      expect(window.contentSize, p.size, reason: '$p');
    }
  }, variant: _desktop);

  testWidgets('a save says whether the whole window is on one display', (
    tester,
  ) async {
    final store = MemoryPreferenceStore();
    final window = _FakeWindow(frameExtra: frame);
    final memory = _memory(window, store)
      ..restore()
      ..start();
    Future<bool?> saveAt(Offset at, {Size size = const Size(1000, 600)}) async {
      window.change(at: at, size: size);
      await tester.pump(const Duration(seconds: 1));
      return _saved(store)?.inside;
    }

    expect(await saveAt(const Offset(100, 100)), isTrue);
    // Snapped to the left edge: the invisible border sticks out 7 dp.
    expect(await saveAt(const Offset(-7, 0)), isTrue);
    expect(await saveAt(const Offset(1500, 100)), isFalse, reason: 'across');
    expect(await saveAt(const Offset(-300, 100)), isFalse, reason: 'parked');
    // Wholly on the second display.
    expect(await saveAt(const Offset(2000, 200)), isTrue);
    // The frame counts: the content fits above the panel, the borders don't.
    expect(
      await saveAt(const Offset(100, 420), size: const Size(1000, 600)),
      isFalse,
    );
    memory.stop();
  }, variant: _desktop);

  testWidgets('the first run fits a small screen at a big scale', (
    tester,
  ) async {
    final window = _FakeWindow(displays: scaled, frameExtra: frame);
    _memory(window, MemoryPreferenceStore()).restore();
    expect(window.contentSize, const Size(1265, 683));
    expect(window.centred, 1);
  }, variant: _desktop);

  testWidgets('a saved size is kept within the minimum and the biggest '
      'display', (tester) async {
    final big = _storeWith(
      const WindowPlacement(size: Size(5000, 3000), position: Offset(0, 0)),
    );
    final window = _FakeWindow();
    _memory(window, big).restore();
    expect(window.contentSize, const Size(1920, 1040));

    final small = _storeWith(
      const WindowPlacement(size: Size(300, 200), position: Offset(0, 0)),
    );
    final window2 = _FakeWindow();
    _memory(window2, small).restore();
    expect(window2.contentSize, const Size(800, 560));
  }, variant: _desktop);

  testWidgets('a change is saved once it settles', (tester) async {
    final store = MemoryPreferenceStore();
    final window = _FakeWindow();
    _memory(window, store)
      ..restore()
      ..start();
    // A drag: many moves, a few ms apart.
    for (var x = 100.0; x < 200; x += 10) {
      window.change(at: Offset(x, 60));
      await tester.pump(const Duration(milliseconds: 30));
    }
    window.change(size: const Size(1000, 640));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_saved(store), isNull, reason: 'not while it is still moving');
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      _saved(store),
      const WindowPlacement(
        size: Size(1000, 640),
        position: Offset(190, 60),
        inside: true,
      ),
    );
  }, variant: _desktop);

  testWidgets('a close saves at once', (tester) async {
    final store = MemoryPreferenceStore();
    final window = _FakeWindow();
    _memory(window, store)
      ..restore()
      ..start();
    window.change(size: const Size(900, 600), at: const Offset(40, 40));
    window.listener!(WindowChange.closing);
    expect(
      _saved(store),
      const WindowPlacement(
        size: Size(900, 600),
        position: Offset(40, 40),
        inside: true,
      ),
    );
  }, variant: _desktop);

  testWidgets('maximising keeps the size it goes back to', (tester) async {
    final store = MemoryPreferenceStore();
    final window = _FakeWindow();
    final memory = _memory(window, store)
      ..restore()
      ..start();
    window.change(size: const Size(1000, 700), at: const Offset(200, 100));
    await tester.pump(const Duration(seconds: 1));
    // Maximised, the window is the display's size.
    window.change(
      maximized: true,
      size: const Size(1920, 1000),
      at: Offset.zero,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      _saved(store),
      const WindowPlacement(
        size: Size(1000, 700),
        position: Offset(200, 100),
        maximized: true,
        inside: true,
      ),
    );

    // The next run opens maximised, and un-maximising gives 1000 × 700.
    memory.stop();
    final next = _FakeWindow();
    _memory(next, store).restore();
    expect(next.isMaximized, isTrue);
    expect(next.contentSize, const Size(1000, 700));
  }, variant: _desktop);

  testWidgets('it never opens full screen, even when closed full screen from '
      'the player', (tester) async {
    for (final maximisedBefore in [false, true]) {
      final store = MemoryPreferenceStore();
      final window = _FakeWindow();
      _memory(window, store)
        ..restore()
        ..start();
      window.change(size: const Size(1100, 650), at: const Offset(300, 200));
      await tester.pump(const Duration(seconds: 1));
      if (maximisedBefore) {
        window.change(maximized: true, size: const Size(1920, 1000));
        await tester.pump(const Duration(seconds: 1));
      }
      final before = _saved(store);
      // The player goes full screen, and the app is closed from there.
      window.change(full: true, size: const Size(1920, 1080), at: Offset.zero);
      await tester.pump(const Duration(seconds: 1));
      window.listener!(WindowChange.closing);
      expect(_saved(store), before, reason: 'maximised: $maximisedBefore');
      expect(_saved(store)!.maximized, maximisedBefore);

      final next = _FakeWindow();
      _memory(next, store).restore();
      expect(next.isFullScreen, isFalse);
      expect(next.isMaximized, maximisedBefore);
      expect(next.contentSize, const Size(1100, 650));
    }
  }, variant: _desktop);

  testWidgets('a minimised window is not saved', (tester) async {
    final store = _storeWith(
      const WindowPlacement(size: Size(1000, 700), position: Offset(50, 50)),
    );
    final window = _FakeWindow();
    _memory(window, store)
      ..restore()
      ..start();
    // Windows parks a minimised window at (-32000, -32000).
    window
      ..isMinimized = true
      ..change(at: const Offset(-32000, -32000), size: const Size(160, 28));
    await tester.pump(const Duration(seconds: 1));
    window.listener!(WindowChange.closing);
    expect(
      _saved(store),
      const WindowPlacement(size: Size(1000, 700), position: Offset(50, 50)),
    );
  }, variant: _desktop);

  testWidgets('a damaged saved value opens the default window', (tester) async {
    for (final bad in [
      'not json',
      '[]',
      '{}',
      '{"w": -5, "h": 600}',
      '{"w": "1200", "h": 600}',
      '{"w": 1e400, "h": 600}',
      '{"w": 0, "h": 0, "max": true}',
    ]) {
      final store = MemoryPreferenceStore({PreferenceKeys.window: bad});
      final window = _FakeWindow();
      _memory(window, store).restore();
      expect(window.contentSize, const Size(1280, 720), reason: bad);
      expect(window.isMaximized, isFalse, reason: bad);
    }
    // A position half there is no position.
    final half = WindowPlacement.decode(
      jsonEncode({'w': 1000, 'h': 700, 'x': 5}),
    );
    expect(half, const WindowPlacement(size: Size(1000, 700)));
  }, variant: _desktop);

  testWidgets('the placement goes through the preference store', (
    tester,
  ) async {
    // MemoryPreferenceStore, like the real one, keeps only known keys.
    expect(PreferenceKeys.all, contains(PreferenceKeys.window));
    const p = WindowPlacement(
      size: Size(1234.5, 678),
      position: Offset(-20, 30),
      maximized: true,
    );
    expect(WindowPlacement.decode(p.encode()), p);
    const q = WindowPlacement(
      size: Size(900, 600),
      position: Offset(10, 20),
      inside: true,
    );
    expect(WindowPlacement.decode(q.encode()), q);
    // A placement from before "inside" was saved isn't inside.
    expect(
      WindowPlacement.decode('{"w":900,"h":600,"x":10,"y":20,"max":false}'),
      const WindowPlacement(size: Size(900, 600), position: Offset(10, 20)),
    );
  }, variant: _desktop);

  testWidgets('on a tiling compositor the maximised flag is ignored', (
    tester,
  ) async {
    // Hyprland says every window is maximised, tiled or floating.
    final store = _storeWith(
      const WindowPlacement(size: Size(1100, 700), maximized: true),
    );
    final window = _FakeWindow()..isMaximized = true;
    final memory =
        WindowMemory(window, store, positions: false, maximizes: false)
          ..restore()
          ..start();
    expect(window.contentSize, const Size(1100, 700));
    // It doesn't ask to be maximised (the fake would stay so anyway).
    expect(_saved(store)!.maximized, isTrue, reason: 'nothing saved yet');
    window.change(size: const Size(1000, 650));
    await tester.pump(const Duration(seconds: 1));
    expect(_saved(store), const WindowPlacement(size: Size(1000, 650)));
    memory.stop();

    final next = _FakeWindow();
    WindowMemory(next, store, positions: false, maximizes: false).restore();
    expect(next.isMaximized, isFalse);
    expect(next.contentSize, const Size(1000, 650));

    // A placement saved elsewhere as maximised doesn't maximise it here.
    final elsewhere = _FakeWindow();
    WindowMemory(
      elsewhere,
      _storeWith(const WindowPlacement(size: Size(900, 600), maximized: true)),
      positions: false,
      maximizes: false,
    ).restore();
    expect(elsewhere.isMaximized, isFalse);
  }, variant: _desktop);

  testWidgets('which compositors are tiling ones', (tester) async {
    const hypr = {
      'WAYLAND_DISPLAY': 'wayland-1',
      'HYPRLAND_INSTANCE_SIGNATURE': 'abc',
    };
    expect(onTilingCompositor(hypr), !_windows);
    expect(
      onTilingCompositor({'WAYLAND_DISPLAY': 'wayland-1', 'SWAYSOCK': '/s'}),
      !_windows,
    );
    expect(
      onTilingCompositor({'WAYLAND_DISPLAY': 'wayland-1', 'NIRI_SOCKET': '/n'}),
      !_windows,
    );
    // KDE and GNOME: no.
    expect(onTilingCompositor({'WAYLAND_DISPLAY': 'wayland-0'}), isFalse);
    // An X11 window under Hyprland (XWayland): not a Wayland one.
    expect(onTilingCompositor({...hypr, 'GDK_BACKEND': 'x11'}), isFalse);
  }, variant: _desktop);

  test("GDK's choice of Wayland or X11", () {
    expect(onWayland({'WAYLAND_DISPLAY': 'wayland-0'}), isTrue);
    expect(onWayland({'DISPLAY': ':0'}), isFalse);
    expect(
      onWayland({'WAYLAND_DISPLAY': 'wayland-0', 'GDK_BACKEND': 'x11'}),
      isFalse,
    );
    expect(
      onWayland({'WAYLAND_DISPLAY': 'wayland-0', 'GDK_BACKEND': 'x11,wayland'}),
      isFalse,
    );
    expect(onWayland({'GDK_BACKEND': 'wayland'}), isTrue);
    expect(
      onWayland({'WAYLAND_DISPLAY': 'wayland-1', 'GDK_BACKEND': '*'}),
      isTrue,
    );
    expect(onWayland({'WAYLAND_DISPLAY': ''}), isFalse);
  });
}
