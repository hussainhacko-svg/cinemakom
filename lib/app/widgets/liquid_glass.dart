import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/diagnostics/event_log.dart';
import '../../core/platform/platform_info.dart';
import '../../core/storage/preferences.dart';
import '../theme/marquee_colors.dart';

/// `--dart-define=CINEMAKOM_LIQUID_GLASS=false` keeps the tab bar solid,
/// to compare frame times with and without the glass.
const _glassSwitch = bool.fromEnvironment(
  'CINEMAKOM_LIQUID_GLASS',
  defaultValue: true,
);

/// The floating tab bar's liquid glass on this device (DESIGN.md §5;
/// owner, 2026-12-10: phones only, and the user can turn it off).
enum LiquidGlassMode {
  /// This device can't run it: desktop, a renderer without shaders over
  /// the backdrop (Skia), or a low-RAM (Android Go) phone. No setting.
  unsupported,

  /// Glass: turned on in Settings.
  on,

  /// Solid: the default (owner, 2026-12-10), or turned off in Settings.
  off,

  /// Turned off by itself: it made frames late here ([LiquidGlass]'s
  /// frame watch). Settings can turn it on again.
  slow;

  /// The bar is glass.
  bool get shown => this == on;
}

/// What the floating tab bar is on this device ([LiquidGlassMode]).
///
/// Glass only on an Android phone whose renderer can bend the backdrop
/// (Impeller) and that isn't a low-RAM device; never on desktop. The TV and
/// tablets don't show the floating bar. It is off until Settings → General
/// → Liquid glass turns it on ([LiquidGlassNotifier.setOn]); a device where it
/// makes frames late turns it off by itself ([LiquidGlassNotifier.tooSlow]).
/// Kept in [PreferenceKeys.liquidGlass].
final liquidGlassProvider =
    NotifierProvider<LiquidGlassNotifier, LiquidGlassMode>(
      LiquidGlassNotifier.new,
    );

class LiquidGlassNotifier extends Notifier<LiquidGlassMode> {
  /// Test override for whether the renderer can bend the backdrop.
  @visibleForTesting
  static bool? debugBendsOverride;

  static bool get _bends =>
      debugBendsOverride ?? ui.ImageFilter.isShaderFilterSupported;

  PreferenceStore get _store => ref.read(preferenceStoreProvider).requireValue;

  @override
  LiquidGlassMode build() {
    if (!_glassSwitch ||
        !isMobile ||
        hasLiquidGlass ||
        isLowRamDevice ||
        !_bends) {
      return LiquidGlassMode.unsupported;
    }
    final store = ref.watch(preferenceStoreProvider).requireValue;
    return switch (store.getString(PreferenceKeys.liquidGlass)) {
      'on' => LiquidGlassMode.on,
      'slow' => LiquidGlassMode.slow,
      _ => LiquidGlassMode.off,
    };
  }

  /// Settings: glass on or off. On again after [tooSlow] gives it another
  /// try (the frame watch starts over).
  Future<void> setOn(bool on) async {
    if (state == LiquidGlassMode.unsupported) return;
    state = on ? LiquidGlassMode.on : LiquidGlassMode.off;
    logEvent('glass', on ? 'liquid glass on' : 'liquid glass off');
    await _store.setString(PreferenceKeys.liquidGlass, on ? 'on' : 'off');
  }

  /// The glass made frames late: solid from now on, on this device, until
  /// Settings turns it on again.
  void tooSlow(String why) {
    if (state != LiquidGlassMode.on) return;
    state = LiquidGlassMode.slow;
    logEvent('glass', 'liquid glass off, too slow: $why');
    _store.setString(PreferenceKeys.liquidGlass, 'slow');
  }

  /// Glass on or off for this session only, saving nothing: the
  /// frame-time test compares the two (integration_test/
  /// glass_perf_test.dart).
  @visibleForTesting
  void debugSet(LiquidGlassMode mode) => state = mode;
}

/// A capsule of liquid glass in the manner of Apple's (DESIGN.md §5, the
/// floating tab bar; owner, 2026-12-10): the page behind shows through
/// blurred, more vivid and only a little darkened, with a faint sheen; a
/// narrow band at the rim bends it as the glass curves away; a thin bright
/// rim is brightest facing the top left and the bottom right. The selected
/// tab's capsule, the [lens], gets a rim of its own
/// (`shaders/liquid_glass.frag`). Only where [liquidGlassProvider] allows
/// it: the shader needs Impeller.
///
/// It costs a copy of the screen behind it on every frame, so it watches
/// the raster thread while it's on screen: if the median frame takes
/// longer than the display's frame for [strikes] windows of [window]
/// frames in a row, it turns the glass off ([LiquidGlassNotifier.tooSlow]).
class LiquidGlass extends ConsumerStatefulWidget {
  const LiquidGlass({
    super.key,
    required this.radius,
    required this.child,
    this.lens,
    this.lensRadius = 0,
    this.tint,
    this.sheen = 0.04,
    this.blur = 5,
    this.bevel = 10,
    this.thickness = 12,
    this.dispersion = 0.02,
    this.saturation = 1.5,
    this.rimWidth = 1.2,
    this.rim = 0.55,
    this.lensRim = 0.45,
  });

  /// The capsule's corner radius, in logical pixels.
  final double radius;
  final Widget child;

  /// The selected tab's capsule, in this box's own coordinates, and its
  /// corner radius; none if null.
  final Rect? lens;
  final double lensRadius;

  /// A darkening over the page (its alpha: how much), then a white sheen
  /// (0 to 1). Defaults to the active palette's `glassTint`.
  final Color? tint;
  final double sheen;

  /// The blur under the glass (sigma, logical pixels).
  final double blur;

  /// How wide the curved band at the rim is, and how thick the glass is
  /// there (logical pixels): the thicker, the further it bends the page.
  final double bevel;
  final double thickness;

  /// How much red's and blue's index of refraction differ from green's
  /// (1.5).
  final double dispersion;

  /// How vivid the page behind becomes (1: as it is).
  final double saturation;

  /// The bright rim: its width (logical pixels) and strength (0 to 1), and
  /// the selected tab's capsule's.
  final double rimWidth;
  final double rim;
  final double lensRim;

  /// The frame watch: frames per window, and late windows in a row before
  /// the glass goes.
  static const window = 240;
  static const strikes = 2;

  @override
  ConsumerState<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends ConsumerState<LiquidGlass> {
  static Future<ui.FragmentProgram>? _loading;
  static ui.FragmentProgram? _program;

  ui.FragmentShader? _shader;
  final _raster = <int>[];
  var _late = 0;

  @override
  void initState() {
    super.initState();
    final program = _program;
    if (program != null) {
      _shader = program.fragmentShader();
    } else if (ui.ImageFilter.isShaderFilterSupported) {
      (_loading ??= ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      )).then((program) {
        _program = program;
        if (mounted) setState(() => _shader = program.fragmentShader());
      }).ignore();
    }
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _shader?.dispose();
    super.dispose();
  }

  void _onTimings(List<ui.FrameTiming> timings) {
    if (!mounted || _shader == null) return;
    // Only while the glass is on screen: not under the player or a page
    // pushed over the tabs.
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    for (final t in timings) {
      _raster.add(t.rasterDuration.inMicroseconds);
    }
    if (_raster.length < LiquidGlass.window) return;
    _raster.sort();
    final median = _raster[_raster.length ~/ 2];
    _raster.clear();
    final hz = View.of(context).display.refreshRate;
    final budget = 1e6 / (hz > 0 ? hz : 60);
    _late = median > budget ? _late + 1 : 0;
    if (_late < LiquidGlass.strikes) return;
    ref
        .read(liquidGlassProvider.notifier)
        .tooSlow(
          'median raster ${(median / 1000).toStringAsFixed(1)} ms, '
          'over the ${(budget / 1000).toStringAsFixed(1)} ms frame '
          '($hz Hz), ${LiquidGlass.strikes} times in a row',
        );
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    final w = widget;
    final tint = w.tint ?? context.palette.glassTint;
    // The bar's own animations (the pill, the icons) repaint inside their
    // boundary, never the filter.
    final child = RepaintBoundary(child: w.child);
    // A plain rounded rectangle, the shape the shader draws its edge on:
    // a superellipse would cut its fine line where they differ.
    return ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(w.radius)),
      child: shader == null
          // Until the shader has loaded: the tint alone.
          ? DecoratedBox(
              decoration: BoxDecoration(color: tint),
              child: child,
            )
          : _GlassFilter(
              shader: shader,
              pixelRatio: MediaQuery.devicePixelRatioOf(context),
              tint: tint,
              glass: w,
              child: child,
            ),
    );
  }
}

class _GlassFilter extends SingleChildRenderObjectWidget {
  const _GlassFilter({
    required this.shader,
    required this.pixelRatio,
    required this.tint,
    required this.glass,
    super.child,
  });

  final ui.FragmentShader shader;
  final double pixelRatio;
  final Color tint;
  final LiquidGlass glass;

  @override
  _RenderGlass createRenderObject(BuildContext context) =>
      _RenderGlass(shader, pixelRatio, tint, glass);

  @override
  void updateRenderObject(BuildContext context, _RenderGlass render) {
    render
      ..shader = shader
      ..pixelRatio = pixelRatio
      ..tint = tint
      ..glass = glass;
  }
}

/// Puts the backdrop filter under its child. The shader needs to know
/// where on the backdrop the glass is, so the filter is made at paint time
/// from the box's place on screen, and kept until that place, its size or
/// the glass changes.
class _RenderGlass extends RenderProxyBox {
  _RenderGlass(this._shader, this._pixelRatio, this._tint, this._glass);

  ui.FragmentShader _shader;
  set shader(ui.FragmentShader value) {
    if (identical(value, _shader)) return;
    _shader = value;
    _filterFor = null;
    markNeedsPaint();
  }

  double _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  Color _tint;
  set tint(Color value) {
    if (value == _tint) return;
    _tint = value;
    _filterFor = null;
    markNeedsPaint();
  }

  LiquidGlass _glass;
  set glass(LiquidGlass value) {
    if (identical(value, _glass)) return;
    _glass = value;
    _filterFor = null;
    markNeedsPaint();
  }

  /// Where on the backdrop, in pixels, the kept filter was made for.
  Rect? _filterFor;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  ui.ImageFilter _filter(Rect place) {
    final g = _glass;
    final r = _pixelRatio;
    var i = 2; // 0 and 1 are uSize, set by the engine.
    void set(double v) => _shader.setFloat(i++, v);

    set(place.left);
    set(place.top);
    set(place.width);
    set(place.height);
    set(g.radius * r);
    set(g.bevel * r);
    set(g.thickness * r);
    set(g.dispersion);
    set(_tint.r);
    set(_tint.g);
    set(_tint.b);
    set(_tint.a);
    set(g.sheen);
    set(g.saturation);
    set(g.rimWidth * r);
    set(g.rim);
    final lens = g.lens;
    if (lens == null) {
      for (var k = 0; k < 4; k++) {
        set(0);
      }
    } else {
      set(place.left + lens.left * r);
      set(place.top + lens.top * r);
      set(lens.width * r);
      set(lens.height * r);
    }
    set(g.lensRadius * r);
    set(g.lensRim);
    // The blur first, then the glass over the blurred page: one filter, so
    // the shader's coordinates are the screen's. (A blur filter of its own
    // moved them; blurring in the shader left ghost copies of text.)
    return ui.ImageFilter.compose(
      outer: ui.ImageFilter.shader(_shader),
      inner: ui.ImageFilter.blur(
        sigmaX: g.blur,
        sigmaY: g.blur,
        tileMode: TileMode.mirror,
      ),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final place =
        (localToGlobal(Offset.zero) * _pixelRatio) & size * _pixelRatio;
    final layer = this.layer ??= BackdropFilterLayer();
    if (place != _filterFor || layer.filter == null) {
      layer.filter = _filter(place);
      _filterFor = place;
    }
    context.pushLayer(layer, super.paint, offset);
  }
}
