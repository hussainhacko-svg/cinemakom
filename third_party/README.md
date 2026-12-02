# Vendored packages

Packages we build from a copy here instead of pub.dev, through
`dependency_overrides` in `pubspec.yaml`. Each one says which upstream version
it is and what we changed, so it can be compared and updated.

## media_kit_video 2.0.1

From pub.dev ([media-kit/media-kit](https://github.com/media-kit/media-kit),
MIT, `LICENSE`), without its example app and its iOS and macOS code (Apple
platforms aren't supported, AGENTS.md).

**Changed: Linux only** (`linux/`). Windows, Android and the Dart code are
upstream's. Nothing else changed:

- **The render waits for a frame's display time only while the video is
  alone on screen** (2026-11-27, docs/PLAYER.md §14): `VideoOutput` keeps a
  `block_for_target_time` flag (atomic, 1 by default) that `texture_gl.cc`
  passes as `MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME`; the app sets it through
  a new channel method, `VideoOutputManager.SetBlockForTargetTime`
  (`handle`: string, `block`: bool), from `MediaKitEngine.setVideoAlone`.
  Files: `video_output.{h,cc}`, `video_output_manager.{h,cc}`,
  `media_kit_video_plugin.cc`, `texture_gl.cc`, each marked `Cinemakom`.

- **Flutter's EGL display without a current context** (2026-12-02,
  docs/PLAYER.md §13): Flutter 3.50's Linux embedder leaves no EGL context
  current on the platform thread, where `video_output_new` looked for it,
  so the video fell back to S/W rendering (every frame drawn on the CPU:
  4K lagged on every machine). Then `video_output.cc` gets the display the
  way Flutter does (`eglGetPlatformDisplayEXT` on GDK's Wayland or X11
  display) and chooses Flutter's config attributes; it and `texture_gl.cc`
  leave no context current where they found none; and `texture_gl.cc`
  deletes a disposed texture's Flutter-side name in the next populate, on
  the raster thread, where Flutter's context is current. Marked `Cinemakom`.

- **The video in its own Wayland subsurface, a prototype** (2026-12-02,
  docs/PLAYER_PERF.md): off unless `CINEMAKOM_VIDEO_LAYER=1` (Wayland only).
  New files `video_layer.cc` and `include/media_kit_video/video_layer.h`:
  a subsurface between the window and Flutter's, with a render thread that
  presents on the compositor's frame callbacks and reports each swap to mpv
  (display sync by default, `CINEMAKOM_VIDEO_LAYER_SYNC=audio` for audio
  sync). `video_output.cc` makes it after mpv's renderer and stops it first
  on dispose; its update callback wakes the layer instead of the texture;
  `video_output_uses_layer` keeps `texture_gl.cc`'s populate from rendering.
  `CMakeLists.txt` adds the file and links `wayland-client` and
  `wayland-egl`. Marked `Cinemakom`.

**To update:** copy the new version over this one (keeping the exclusions
above), then re-apply the changes listed here and check them against
docs/PLAYER.md §14.
