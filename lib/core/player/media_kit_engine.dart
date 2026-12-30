import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;

import '../diagnostics/event_log.dart';
import '../platform/app_dirs.dart';
import '../platform/freed_memory.dart';
import '../platform/platform_info.dart';
import 'player_engine.dart';
import 'subtitle_fonts.dart';

/// Starts media_kit, once, before the first player (`main`).
///
/// Desktop builds carry their own libmpv (`lib/libmpv.so.2` in the Linux
/// AppImage, `libmpv-2.dll` next to `cinemakom.exe` on Windows;
/// docs/PACKAGING.md §3–§4), and media_kit must use that one. Left to itself
/// it honors `LIBMPV_LIBRARY_PATH` and then system library names, which can
/// load a second libmpv alongside the one `media_kit_video` linked and abort
/// as a video opens.
///
/// This covers media_kit's players only: media_kit_video's decoder check
/// calls `NativeLibrary.ensureInitialized()` again with no path, which
/// forgets this one. Linux AppRun and Windows `main.cpp` also set
/// `LIBMPV_LIBRARY_PATH` to the bundled library to cover that check.
void initMediaKit() => MediaKit.ensureInitialized(libmpv: bundledLibmpv());

/// The bundled libmpv next to the app (`<app>/lib/libmpv.so.2` on Linux,
/// `<app>\libmpv-2.dll` on Windows), else `null` (Android, or a Linux
/// development build on the system's libmpv).
@visibleForTesting
String? bundledLibmpv({
  String? executable,
  bool? isWindowsOverride,
  bool Function(String path)? exists,
}) {
  final win = isWindowsOverride ?? (executable == null && Platform.isWindows);
  if (executable == null && !Platform.isLinux && !win) return null;
  final exe = executable ?? Platform.resolvedExecutable;
  final path = win
      ? p.windows.join(p.windows.dirname(exe), 'libmpv-2.dll')
      : p.posix.join(p.posix.dirname(exe), 'lib', 'libmpv.so.2');
  return (exists ?? (f) => File(f).existsSync())(path) ? path : null;
}

/// The libmpv files mapped in [maps] (`/proc/self/maps`'s text). More than
/// one is two libmpv in one process, which crashes as a video opens: a
/// plugin linked to the system's libmpv next to the app's own (issues #6
/// and #15).
@visibleForTesting
Set<String> mappedLibmpv(String maps) => {
  for (final line in maps.split('\n'))
    if (line.lastIndexOf(' /') case final at when at >= 0)
      if (line.substring(at + 1) case final path
          when p.posix.basename(path).startsWith('libmpv.so'))
        path,
};

bool _libmpvChecked = false;

/// Logs, urgently, when this process has more than one libmpv mapped. Once,
/// on Linux, after the first player (by then the app's and the video
/// plugin's are both loaded).
void _checkOneLibmpv() {
  if (_libmpvChecked || !Platform.isLinux) return;
  _libmpvChecked = true;
  try {
    final found = mappedLibmpv(File('/proc/self/maps').readAsStringSync());
    if (found.length > 1) {
      logEvent(
        'player',
        'two libmpv loaded, a crash is likely: ${found.join(', ')}',
        urgent: true,
      );
    }
  } on Object {
    // No /proc: nothing to check.
  }
}

/// [PlayerEngine] on media_kit (libmpv). The only file that imports
/// media_kit. Desktop only: the Android APK has no mpv, and iOS and Apple TV
/// play with AVPlayer. Options and
/// their reasons: docs/PLAYER.md §5 and §13.
class MediaKitEngine implements PlayerEngine {
  MediaKitEngine({this.recreatePerFile = false})
    : _asksForLayer = _layerWanted() {
    FreedMemory.engineOpened();
  }

  /// Whether new engines may put the video in a layer. The screenshot tests
  /// turn it off: Flutter's screenshots can't see the layer.
  static bool videoLayerAllowed = true;

  /// Linux on Wayland asks media_kit_video for the video layer (its own
  /// subsurface, docs/PLAYER_PERF.md), unless `CINEMAKOM_VIDEO_LAYER=0`.
  static bool _layerWanted() {
    if (!Platform.isLinux || !videoLayerAllowed) return false;
    final env = Platform.environment;
    return env['CINEMAKOM_VIDEO_LAYER'] != '0' &&
        (env['WAYLAND_DISPLAY'] ?? '').isNotEmpty &&
        env['GDK_BACKEND'] != 'x11';
  }

  /// Create a new native player for every [open]. Only the tests ask for it:
  /// it was for Android, before ExoPlayer (PLAYER.md §13).
  final bool recreatePerFile;

  /// Asked for the layer when this engine was made ([_layerWanted]). If
  /// media_kit_video can't make one (no wl_subcompositor, no EGL surface)
  /// [buildVideo] draws the texture instead, on the black window that a
  /// transparent player shows: the same picture.
  @override
  bool get videoUnderApp => _asksForLayer;
  final bool _asksForLayer;

  /// mpv's counters, by the names [frameStats] uses.
  static const _frameCounters = {
    'dropped': 'frame-drop-count',
    'decoder_dropped': 'decoder-frame-drop-count',
    'late': 'vo-delayed-frame-count',
    // With video-sync=display-*: frames shown at the wrong refresh.
    'mistimed': 'mistimed-frame-count',
  };

  @override
  Future<Map<String, int>> frameStats() async {
    final player = _player;
    if (player == null || _disposed) return const {};
    final native = player.platform! as NativePlayer;
    final stats = <String, int>{};
    for (final MapEntry(:key, :value) in _frameCounters.entries) {
      try {
        if (int.tryParse(await native.getProperty(value)) case final n?) {
          stats[key] = n;
        }
      } on Object {
        continue;
      }
    }
    return stats;
  }

  /// [setVideoAlone]'s last wish, applied again to each new video output.
  bool _videoAlone = true;

  /// media_kit_video's channel; `SetBlockForTargetTime` is our addition to
  /// its Linux code (third_party/README.md).
  static const _videoChannel = MethodChannel(
    'com.alexmercerind/media_kit_video',
  );

  @override
  Future<void> setVideoAlone(bool alone) async {
    if (_videoAlone == alone) return;
    _videoAlone = alone;
    await _applyVideoAlone(_player);
  }

  /// Linux only: the texture's wait (docs/PLAYER.md §14). The video output
  /// exists from the first frame; a call before it changes nothing, so
  /// [_ensurePlayer] calls this again then.
  Future<void> _applyVideoAlone(Player? player) async {
    if (!isLinux || player == null || _disposed) return;
    try {
      final handle = await (player.platform! as NativePlayer).handle;
      if (_disposed || !identical(_player, player)) return;
      await _videoChannel.invokeMethod<void>(
        'VideoOutputManager.SetBlockForTargetTime',
        {'handle': '$handle', 'block': _videoAlone},
      );
    } on Object {
      // The player was closed meanwhile; the next output starts waiting.
    }
  }

  static int get _bufferBytes => (isDesktop ? 192 : 64) * 1024 * 1024;

  static Map<String, String> get _options => {
    'ytdl': 'no',
    'network-timeout': '20',
    'demuxer-readahead-secs': '20',
    'cache-secs': isDesktop ? '60' : '30',
    // mpv's frame dropping misjudges 4K on phones: it dropped about 1 frame
    // in 40 that wasn't late, a visible stutter. With it off: 0 dropped,
    // 0 late, full frame rate (PLAYER.md §13).
    if (!isDesktop) 'framedrop': 'no',
  };

  /// Directory for mpv's disk cache on desktop. Without `demuxer-cache-dir`,
  /// Windows libmpv fails with "Failed to create file cache." and keeps the
  /// buffer in RAM; on Linux this also keeps the cache out of tmpfs `/tmp`.
  static String? _diskCacheDir() {
    final base = AppDirs.current?.cache;
    final path = base != null
        ? p.join(base, 'mpv-cache')
        : p.join(Directory.systemTemp.path, 'cinemakom-mpv-cache');
    try {
      Directory(path).createSync(recursive: true);
      return path;
    } on Object {
      return null;
    }
  }

  Player? _player;

  /// Native players made and not yet disposed, across engines: a test
  /// checks none is left behind (one nobody holds would play on).
  @visibleForTesting
  static int get livePlayers => _livePlayers;
  static int _livePlayers = 0;

  /// The current video output, once it's known whether it's a layer.
  final _video = ValueNotifier<_VideoOutput?>(null);

  /// How the layer fits the video into the window: mpv's options, since
  /// the layer has the whole window ([buildVideo]'s fit).
  BoxFit _layerFit = BoxFit.contain;
  final _subscriptions = <StreamSubscription<Object?>>[];

  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _aspectRatio = StreamController<double>.broadcast();
  int? _width;
  int? _height;
  final _buffered = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final _subtitleErrors = StreamController<String>.broadcast();
  final _subtitleText = StreamController<List<String>>.broadcast();

  double _rate = 1;
  double _volume = 100;
  double _subtitleScale = 1;
  Duration _subtitleDelay = Duration.zero;
  TextDirection? _styledDirection;
  bool _disposed = false;

  @override
  bool get supportsStyledSubtitles => true;

  /// mpv reports blips it gets over by itself (PLAYER.md §13).
  @override
  bool get errorsStopPlayback => false;

  @override
  bool get retriesFailedOpens => false;

  /// mpv falls back to software decoding by itself (`hwdec=auto`), and its
  /// error text isn't parsed (PLAYER.md §13).
  @override
  bool isDecoderError(String error) => false;

  @override
  Stream<Duration> get position => _position.stream;
  @override
  Stream<Duration> get duration => _duration.stream;
  @override
  Stream<double> get aspectRatio => _aspectRatio.stream;
  @override
  Stream<Duration> get buffered => _buffered.stream;
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Stream<bool> get buffering => _buffering.stream;
  @override
  Stream<bool> get completed => _completed.stream;
  @override
  Stream<String> get errors => _errors.stream;
  @override
  Stream<String> get subtitleErrors => _subtitleErrors.stream;
  @override
  Stream<List<String>> get subtitleText => _subtitleText.stream;

  @override
  Duration get currentPosition => _player?.state.position ?? Duration.zero;
  @override
  Duration get currentDuration => _player?.state.duration ?? Duration.zero;

  /// The native player for the next file, or `null` when the engine was
  /// closed meanwhile (then nothing new is made, and one being set up is
  /// left to [dispose], which already closed it).
  Future<Player?> _ensurePlayer({required bool fresh}) async {
    final existing = _player;
    if (existing != null && !fresh) return existing;
    if (existing != null) await _release(existing);
    if (_disposed) return null;

    final player = Player(
      configuration: PlayerConfiguration(
        bufferSize: _bufferBytes,
        libass: true,
      ),
    );
    _livePlayers++;
    _player = player;
    _checkOneLibmpv();
    bool gone() => _disposed || !identical(_player, player);
    final native = player.platform! as NativePlayer;
    try {
      for (final MapEntry(:key, :value) in _options.entries) {
        await native.setProperty(key, value);
      }
      // The disk cache fails on Android ("Failed to create file cache") and on
      // Windows unless `demuxer-cache-dir` points to an existing folder.
      final cacheDir = isDesktop ? _diskCacheDir() : null;
      if (cacheDir != null) {
        await native.setProperty('demuxer-cache-dir', cacheDir);
        await native.setProperty('cache-on-disk', 'yes');
      } else {
        await native.setProperty('cache-on-disk', 'no');
      }
      final fonts = await libassFontsDir();
      if (fonts != null) {
        await native.setProperty('sub-fonts-dir', fonts);
        await native.setProperty('sub-font', libassFontFamily);
      }
      // Settings the user picked survive a new native player.
      await player.setRate(_rate);
      await player.setVolume(_volume);
      await native.setProperty('sub-scale', '$_subtitleScale');
      await native.setProperty('sub-delay', _seconds(_subtitleDelay));
      await native.setProperty(
        'sub-ass-style-overrides',
        _directionStyle(_styledDirection),
      );
    } on Object {
      // A player closed while it was set up refuses every call.
      if (gone()) return null;
      rethrow;
    }
    if (gone()) return null;

    final s = player.stream;
    _subscriptions.addAll([
      s.position.listen(_position.add),
      s.duration.listen(_duration.add),
      s.buffer.listen(_buffered.add),
      s.playing.listen(_playing.add),
      s.buffering.listen(_buffering.add),
      s.completed.listen(_completed.add),
      s.error.listen(_onError),
      s.subtitle.listen(_subtitleText.add),
      s.width.listen((w) => _onSize(w, _height)),
      s.height.listen((h) => _onSize(_width, h)),
    ]);
    final controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        linuxVideoLayer: _asksForLayer,
      ),
    );
    if (_asksForLayer) {
      unawaited(_findOutput(player, controller));
    } else {
      _video.value = _VideoOutput(controller, null);
    }
    unawaited(
      controller.waitUntilFirstFrameRendered.then(
        (_) => _applyVideoAlone(player),
        onError: (Object _) {},
      ),
    );
    return player;
  }

  /// Whether media_kit_video made the layer it was asked for: once its
  /// output exists, ask it. Logged, since the texture is the fallback.
  Future<void> _findOutput(Player player, VideoController controller) async {
    bool gone() => _disposed || !identical(_player, player);
    int? layerHandle;
    try {
      await controller.platform.future;
      final handle = await (player.platform! as NativePlayer).handle;
      if (gone()) return;
      final layer = await _videoChannel.invokeMethod<bool>(
        'VideoOutputManager.UsesLayer',
        {'handle': '$handle'},
      );
      if (layer ?? false) layerHandle = handle;
    } on Object {
      if (gone()) return;
    }
    if (gone()) return;
    logEvent(
      'player',
      layerHandle != null
          ? 'video in its own layer'
          : 'no video layer, the texture instead',
      urgent: layerHandle == null,
    );
    if (layerHandle != null) await _applyLayerFit(player);
    if (gone()) return;
    _video.value = _VideoOutput(controller, layerHandle);
  }

  /// [_layerFit] as mpv's options: fit (keepaspect), fill (panscan=1, the
  /// video cropped to the window) and stretch (keepaspect=no).
  Future<void> _applyLayerFit(Player player) async {
    final native = player.platform! as NativePlayer;
    try {
      await native.setProperty(
        'keepaspect',
        _layerFit == BoxFit.fill ? 'no' : 'yes',
      );
      await native.setProperty(
        'panscan',
        _layerFit == BoxFit.cover ? '1.0' : '0.0',
      );
    } on Object {
      // A player closed meanwhile refuses every call.
    }
  }

  /// The player page's fit, from [buildVideo]'s layer.
  void _setLayerFit(BoxFit fit) {
    if (fit == _layerFit) return;
    _layerFit = fit;
    final player = _player;
    if (player != null && !_disposed) unawaited(_applyLayerFit(player));
  }

  /// Shows or hides the layer of [output], from [buildVideo]'s layer.
  void _setLayerVisible(_VideoOutput output, bool visible) {
    if (_disposed || !identical(_video.value, output)) return;
    unawaited(
      _videoChannel
          .invokeMethod<bool>('VideoOutputManager.SetLayerVisible', {
            'handle': '${output.layerHandle}',
            'visible': visible,
          })
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  String? _subtitleUri;

  void _onError(String text) {
    final sub = _subtitleUri;
    // mpv: "Can not open external file <url>." for a subtitle it can't load.
    if (text.contains('external file') || (sub != null && text.contains(sub))) {
      _subtitleErrors.add(text);
    } else {
      _errors.add(text);
    }
  }

  Future<void> _release(Player player) async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    _video.value = null;
    if (identical(_player, player)) _player = null;
    _livePlayers--;
    await player.dispose();
  }

  /// Bumped by every [open]: an older open stops at its next step.
  int _openId = 0;

  /// Opens run one after another, so two never set up or release native
  /// players at once; one overtaken before its turn is skipped.
  Future<void> _opening = Future<void>.value();

  /// Never throws: a file that can't open is reported on [errors], and one
  /// overtaken by a newer open, or by [dispose], just stops.
  @override
  Future<void> open(
    EngineSource source, {
    Duration start = Duration.zero,
    bool play = true,
  }) {
    if (_disposed) return Future<void>.value();
    final id = ++_openId;
    return _opening = _opening.then(
      (_) => _open(id, source, start: start, play: play),
    );
  }

  Future<void> _open(
    int id,
    EngineSource source, {
    required Duration start,
    required bool play,
  }) async {
    bool stale() => id != _openId || _disposed;
    if (stale()) return;
    try {
      final player = await _ensurePlayer(
        fresh: recreatePerFile && _player != null,
      );
      if (player == null || stale()) return;
      await player.open(
        Media(source.uri, httpHeaders: source.headers, start: start),
        play: play,
      );
    } on Object catch (e) {
      if (!stale()) _errors.add('$e');
    }
  }

  /// Runs [action] on the native player, if there is one. One closed under
  /// it (the player screen leaving) refuses the call: that's no error.
  Future<void> _onPlayer(Future<void> Function(Player player) action) async {
    final player = _player;
    if (player == null) return;
    try {
      await action(player);
    } on Object {
      if (_disposed || !identical(_player, player)) return;
      rethrow;
    }
  }

  @override
  Future<void> play() => _onPlayer((p) => p.play());

  @override
  Future<void> pause() => _onPlayer((p) => p.pause());

  @override
  Future<void> seek(Duration position, {bool exact = true}) =>
      _onPlayer((p) => p.seek(position));

  @override
  Future<void> setRate(double rate) {
    _rate = rate;
    return _onPlayer((p) => p.setRate(rate));
  }

  @override
  Future<void> setVolume(double volume) {
    _volume = volume.clamp(0, 100).toDouble();
    return _onPlayer((p) => p.setVolume(_volume));
  }

  @override
  Future<void> setSubtitle(EngineSubtitle? track) => _onPlayer((player) async {
    _subtitleUri = track?.uri;
    if (track == null) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    // Plain tracks: mpv still parses them and sends the text, but Flutter
    // draws it. Styled tracks: libass draws them into the frame.
    await (player.platform! as NativePlayer).setProperty(
      'sub-visibility',
      track.styled ? 'yes' : 'no',
    );
    await player.setSubtitleTrack(
      SubtitleTrack.uri(
        track.uri,
        title: track.title,
        language: track.language,
      ),
    );
  });

  @override
  Future<void> setSubtitleDelay(Duration delay) {
    _subtitleDelay = delay;
    return _onPlayer(
      (p) => (p.platform! as NativePlayer).setProperty(
        'sub-delay',
        _seconds(delay),
      ),
    );
  }

  @override
  Future<void> setSubtitleScale(double scale) {
    _subtitleScale = scale;
    return _onPlayer(
      (p) => (p.platform! as NativePlayer).setProperty('sub-scale', '$scale'),
    );
  }

  @override
  Future<void> setStyledSubtitleDirection(TextDirection? direction) {
    if (direction == _styledDirection) return Future.value();
    _styledDirection = direction;
    return _onPlayer(
      (p) => (p.platform! as NativePlayer).setProperty(
        'sub-ass-style-overrides',
        _directionStyle(direction),
      ),
    );
  }

  /// libass takes a line's direction from its style's Encoding: -1 is the
  /// line's first letter (an Arabic line is then right to left), anything
  /// else is left to right.
  static String _directionStyle(TextDirection? direction) =>
      switch (direction) {
        TextDirection.rtl => 'Encoding=-1',
        TextDirection.ltr => 'Encoding=1',
        null => '',
      };

  @override
  Widget buildVideo({BoxFit fit = BoxFit.contain}) =>
      ValueListenableBuilder<_VideoOutput?>(
        valueListenable: _video,
        builder: (context, output, _) => output == null
            ? const SizedBox.expand()
            : output.layerHandle != null
            // Under the app, the video shows through the player (its own
            // subsurface); a texture here would cover it.
            ? _VideoLayerView(
                key: ObjectKey(output),
                engine: this,
                output: output,
                fit: fit,
              )
            : Video(
                // A new native player gets a new texture.
                key: ObjectKey(output),
                controller: output.controller,
                fit: fit,
                fill: const Color(0x00000000),
                controls: NoVideoControls,
                // Plain subtitles are drawn by the player screen.
                subtitleViewConfiguration: const SubtitleViewConfiguration(
                  visible: false,
                ),
              ),
      );

  void _onSize(int? width, int? height) {
    _width = width;
    _height = height;
    if (width != null && height != null && width > 0 && height > 0) {
      _aspectRatio.add(width / height);
      if (_decoderLoggedFor != _openId) {
        _decoderLoggedFor = _openId;
        unawaited(_logDecoder(width, height));
      }
    }
  }

  /// The open for which [_logDecoder] ran: once per file.
  int _decoderLoggedFor = -1;

  /// The decoder mpv picked for the file, in the flight recorder: hardware
  /// (`vaapi`, `nvdec`, `d3d11va`…), a copy back to memory (`…-copy`), or
  /// software (`no`). A 4K file in software is the first suspect when
  /// playback or the controls aren't smooth.
  Future<void> _logDecoder(int width, int height) async {
    final player = _player;
    if (player == null || _disposed) return;
    final native = player.platform! as NativePlayer;
    Future<String> read(String name) async {
      try {
        return await native.getProperty(name);
      } on Object {
        return '?';
      }
    }

    // The decoder settles a moment after the size is known.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (_disposed || !identical(_player, player)) return;
    final hwdec = await read('hwdec-current');
    final codec = await read('video-format');
    logEvent(
      'player',
      'decoder ${hwdec.isEmpty ? 'no' : hwdec} · $codec $width×$height',
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final player = _player;
    if (player != null) await _release(player);
    // Linux: glibc keeps what mpv freed; give it back once no player is
    // open (docs/MEMORY.md M2, fix 1).
    FreedMemory.engineClosed(played: player != null);
    _video.dispose();
    for (final c in [
      _position,
      _duration,
      _aspectRatio,
      _buffered,
      _playing,
      _buffering,
      _completed,
      _errors,
      _subtitleErrors,
      _subtitleText,
    ]) {
      await c.close();
    }
  }

  static String _seconds(Duration d) => (d.inMilliseconds / 1000).toString();
}

/// A native player's video output: its controller, and the player's handle
/// when the video is in a layer.
class _VideoOutput {
  const _VideoOutput(this.controller, this.layerHandle);
  final VideoController controller;
  final int? layerHandle;
}

/// Where the layer's video shows through. It passes the fit on to mpv, and
/// shows the layer while its page is on screen at all: coming in, leaving
/// (the page under it fades in over the video, as it did over the texture;
/// hidden at once, it flashed black for 7 frames) or half covered. Gone or
/// fully covered, the layer is hidden, so nothing of it stays behind; the
/// pages it could show under are opaque anyway.
class _VideoLayerView extends StatefulWidget {
  const _VideoLayerView({
    super.key,
    required this.engine,
    required this.output,
    required this.fit,
  });

  final MediaKitEngine engine;
  final _VideoOutput output;
  final BoxFit fit;

  @override
  State<_VideoLayerView> createState() => _VideoLayerViewState();
}

class _VideoLayerViewState extends State<_VideoLayerView> {
  ModalRoute<Object?>? _route;
  bool? _shown;

  @override
  void initState() {
    super.initState();
    widget.engine._setLayerFit(widget.fit);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _listen(false);
      _route = route;
      _listen(true);
    }
    _update();
  }

  @override
  void didUpdateWidget(_VideoLayerView old) {
    super.didUpdateWidget(old);
    if (widget.fit != old.fit) widget.engine._setLayerFit(widget.fit);
  }

  @override
  void dispose() {
    _listen(false);
    if (_shown ?? false) widget.engine._setLayerVisible(widget.output, false);
    super.dispose();
  }

  void _listen(bool on) {
    for (final animation in [_route?.animation, _route?.secondaryAnimation]) {
      if (on) {
        animation?.addStatusListener(_onStatus);
      } else {
        animation?.removeStatusListener(_onStatus);
      }
    }
  }

  void _onStatus(AnimationStatus _) => _update();

  /// On screen: the page isn't gone, and no page covers it completely (a
  /// menu or dialog doesn't move [ModalRoute.secondaryAnimation]).
  void _update() {
    final route = _route;
    final shown =
        route == null ||
        (!(route.animation?.isDismissed ?? false) &&
            !(route.secondaryAnimation?.isCompleted ?? false));
    if (shown == _shown) return;
    _shown = shown;
    widget.engine._setLayerVisible(widget.output, shown);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
