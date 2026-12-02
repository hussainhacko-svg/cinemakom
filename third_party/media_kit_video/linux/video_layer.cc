// Cinemakom (docs/PLAYER.md §14): see video_layer.h.
//
// Flutter 3.50 draws a Wayland window's content into a subsurface of the
// window (fl_view_renderer_subsurface.cc), cleared to transparent each frame,
// and paints its background colour on the window underneath. Our subsurface
// goes between the two (place_above the parent: just above the window, below
// its other subsurfaces), so the video shows wherever Flutter draws nothing.
// It takes no input. Its render thread presents with a swap interval of 1,
// so each frame waits for the compositor's frame callback, and reports every
// swap to mpv, which then times the video to the display (display-resample at
// the monitor's real rate), as mpv does in a window of its own.

#include "include/media_kit_video/video_layer.h"

#include <gdk/gdkwayland.h>
#include <wayland-client.h>
#include <wayland-egl.h>

#include <cstring>

#include <epoxy/gl.h>

#include "mpv/render_gl.h"

struct _VideoLayer {
  FlView* view;
  EGLDisplay display;
  EGLContext context;
  EGLSurface egl_surface;
  mpv_handle* handle;
  mpv_render_context* render_context;
  struct wl_display* wl_display;
  struct wl_event_queue* queue;
  struct wl_subcompositor* subcompositor;
  struct wl_surface* surface;
  struct wl_subsurface* subsurface;
  struct wl_egl_window* egl_window;
  gulong size_handler;
  gboolean display_sync;
  // The view's size (logical pixels) and scale, from the GTK thread.
  gint width, height, scale;  // atomic
  // Wakes the render thread: a frame is due, or the size changed.
  GMutex mutex;
  GCond cond;
  gboolean pending;
  gboolean redraw;  // atomic: render even without a new frame (resized)
  gint stop;        // atomic
  GThread* thread;
};

gboolean video_layer_wanted() {
  return g_strcmp0(g_getenv("CINEMAKOM_VIDEO_LAYER"), "1") == 0 &&
         GDK_IS_WAYLAND_DISPLAY(gdk_display_get_default());
}

static void registry_global(void* data,
                            struct wl_registry* registry,
                            uint32_t name,
                            const char* interface,
                            uint32_t version) {
  VideoLayer* self = (VideoLayer*)data;
  if (strcmp(interface, wl_subcompositor_interface.name) == 0) {
    self->subcompositor = (struct wl_subcompositor*)wl_registry_bind(
        registry, name, &wl_subcompositor_interface, 1);
  }
}

static void registry_global_remove(void*, struct wl_registry*, uint32_t) {}

static const struct wl_registry_listener registry_listener = {
    registry_global,
    registry_global_remove,
};

// The view's place in the window, and its size and scale.
static void update_geometry(VideoLayer* self) {
  GtkWidget* widget = GTK_WIDGET(self->view);
  GtkWidget* toplevel = gtk_widget_get_toplevel(widget);
  gint x = 0, y = 0;
  gtk_widget_translate_coordinates(widget, toplevel, 0, 0, &x, &y);
  wl_subsurface_set_position(self->subsurface, x, y);
  GtkAllocation allocation;
  gtk_widget_get_allocation(widget, &allocation);
  g_atomic_int_set(&self->width, MAX(allocation.width, 1));
  g_atomic_int_set(&self->height, MAX(allocation.height, 1));
  g_atomic_int_set(&self->scale, MAX(gtk_widget_get_scale_factor(widget), 1));
  g_atomic_int_set(&self->redraw, 1);
  video_layer_wake(self);
  // The position applies when the window commits.
  gtk_widget_queue_draw(toplevel);
}

static void size_allocate_cb(GtkWidget*, GdkRectangle*, gpointer data) {
  update_geometry((VideoLayer*)data);
}

static gpointer render_thread(gpointer data) {
  VideoLayer* self = (VideoLayer*)data;
  // The GTK thread lets go of the context after creating mpv's renderer.
  gboolean current = FALSE;
  for (int i = 0; i < 400 && !current; i++) {
    current = eglMakeCurrent(self->display, self->egl_surface,
                             self->egl_surface, self->context);
    if (!current) g_usleep(5000);
  }
  if (!current) {
    g_printerr("media_kit: VideoLayer: can't make the context current: 0x%x\n",
               eglGetError());
    return NULL;
  }
  eglSwapInterval(self->display, 1);
  guint64 presented = 0;
  gint64 last_swap = 0, gaps_sum = 0;
  int gaps = 0, early = 0, late = 0;
  gint width = 0, height = 0, scale = 0;
  while (!g_atomic_int_get(&self->stop)) {
    gint w = g_atomic_int_get(&self->width);
    gint h = g_atomic_int_get(&self->height);
    gint s = g_atomic_int_get(&self->scale);
    if (w != width || h != height || s != scale) {
      wl_egl_window_resize(self->egl_window, w * s, h * s, 0, 0);
      wl_surface_set_buffer_scale(self->surface, s);
      width = w, height = h, scale = s;
    }
    uint64_t flags = mpv_render_context_update(self->render_context);
    gboolean redraw = g_atomic_int_compare_and_exchange(&self->redraw, 1, 0);
    // Display sync: mpv picks the frame for each refresh, so it needs a
    // render and a swap on every one (the swap waits for the compositor),
    // new frame or not. Audio sync renders only when mpv has a frame.
    if (!self->display_sync && !(flags & MPV_RENDER_UPDATE_FRAME) && !redraw) {
      g_mutex_lock(&self->mutex);
      if (!self->pending && !g_atomic_int_get(&self->stop)) {
        g_cond_wait_until(&self->cond, &self->mutex,
                          g_get_monotonic_time() + 100 * G_TIME_SPAN_MILLISECOND);
      }
      self->pending = FALSE;
      g_mutex_unlock(&self->mutex);
      continue;
    }
    mpv_opengl_fbo fbo{0, width * scale, height * scale, 0};
    int flip_y = 1;
    int block = self->display_sync ? 0 : 1;
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
        {MPV_RENDER_PARAM_FLIP_Y, &flip_y},
        {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
        {MPV_RENDER_PARAM_INVALID, NULL},
    };
    {
      mpv_render_context_render(self->render_context, params);
      // The surface has alpha, which mpv leaves at 0: the compositor would
      // show the window under it. Make every pixel opaque, colours untouched.
      glBindFramebuffer(GL_FRAMEBUFFER, 0);
      glViewport(0, 0, width * scale, height * scale);
      glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_TRUE);
      glClearColor(0, 0, 0, 1);
      glClear(GL_COLOR_BUFFER_BIT);
      glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    }
    if (!eglSwapBuffers(self->display, self->egl_surface)) {
      g_printerr("media_kit: VideoLayer: swap failed: 0x%x\n", eglGetError());
    }
    mpv_render_context_report_swap(self->render_context);
    // Prototype: how evenly the swaps come (one a refresh, if the swap waits).
    gint64 now = g_get_monotonic_time();
    if (last_swap > 0) {
      gint64 gap = now - last_swap;
      gaps_sum += gap;
      gaps++;
      if (gap < 12000) early++;
      if (gap > 22000) late++;
    }
    last_swap = now;
    if (++presented == 1 || presented % 600 == 0) {
      g_print("media_kit: VideoLayer: %" G_GUINT64_FORMAT " frames presented (%dx%d@%d), "
              "swaps every %.2f ms, %d early (<12 ms), %d late (>22 ms).\n",
              presented, width, height, scale,
              gaps > 0 ? gaps_sum / 1000.0 / gaps : 0.0, early, late);
      gaps_sum = 0, gaps = 0, early = 0, late = 0;
    }
  }
  eglMakeCurrent(self->display, EGL_NO_SURFACE, EGL_NO_SURFACE,
                 EGL_NO_CONTEXT);
  return NULL;
}

VideoLayer* video_layer_new(FlView* view,
                            EGLDisplay display,
                            EGLConfig config,
                            EGLContext context,
                            mpv_handle* handle,
                            mpv_render_context* render_context) {
  GtkWidget* toplevel = gtk_widget_get_toplevel(GTK_WIDGET(view));
  GdkWindow* window = gtk_widget_get_window(toplevel);
  if (window == NULL || !GDK_IS_WAYLAND_WINDOW(window)) return NULL;
  struct wl_surface* parent = gdk_wayland_window_get_wl_surface(window);
  GdkDisplay* gdk_display = gdk_display_get_default();
  struct wl_compositor* compositor =
      gdk_wayland_display_get_wl_compositor(gdk_display);
  if (parent == NULL || compositor == NULL) return NULL;

  VideoLayer* self = g_new0(VideoLayer, 1);
  self->view = view;
  self->display = display;
  self->context = context;
  self->handle = handle;
  self->render_context = render_context;
  self->wl_display = gdk_wayland_display_get_wl_display(gdk_display);
  g_mutex_init(&self->mutex);
  g_cond_init(&self->cond);

  // wl_subcompositor, on a queue of our own so GDK's events aren't touched.
  self->queue = wl_display_create_queue(self->wl_display);
  struct wl_display* wrapped =
      (struct wl_display*)wl_proxy_create_wrapper(self->wl_display);
  wl_proxy_set_queue((struct wl_proxy*)wrapped, self->queue);
  struct wl_registry* registry = wl_display_get_registry(wrapped);
  wl_proxy_wrapper_destroy(wrapped);
  wl_registry_add_listener(registry, &registry_listener, self);
  wl_display_roundtrip_queue(self->wl_display, self->queue);
  wl_registry_destroy(registry);
  if (self->subcompositor == NULL) {
    g_printerr("media_kit: VideoLayer: no wl_subcompositor.\n");
    wl_event_queue_destroy(self->queue);
    g_free(self);
    return NULL;
  }

  self->surface = wl_compositor_create_surface(compositor);
  self->subsurface = wl_subcompositor_get_subsurface(self->subcompositor,
                                                     self->surface, parent);
  wl_subsurface_place_above(self->subsurface, parent);
  wl_subsurface_set_desync(self->subsurface);
  struct wl_region* none = wl_compositor_create_region(compositor);
  wl_surface_set_input_region(self->surface, none);
  wl_region_destroy(none);

  GtkAllocation allocation;
  gtk_widget_get_allocation(GTK_WIDGET(view), &allocation);
  gint scale = MAX(gtk_widget_get_scale_factor(GTK_WIDGET(view)), 1);
  self->egl_window = wl_egl_window_create(
      self->surface, MAX(allocation.width, 1) * scale,
      MAX(allocation.height, 1) * scale);
  self->egl_surface = eglCreateWindowSurface(
      display, config, (EGLNativeWindowType)self->egl_window, NULL);
  if (self->egl_surface == EGL_NO_SURFACE) {
    g_printerr("media_kit: VideoLayer: no EGL surface: 0x%x\n", eglGetError());
    wl_egl_window_destroy(self->egl_window);
    wl_subsurface_destroy(self->subsurface);
    wl_surface_destroy(self->surface);
    wl_subcompositor_destroy(self->subcompositor);
    wl_event_queue_destroy(self->queue);
    g_free(self);
    return NULL;
  }

  // mpv times the video to the display: its real refresh rate, as presents
  // follow the compositor. CINEMAKOM_VIDEO_LAYER_SYNC=audio keeps the clock.
  self->display_sync =
      g_strcmp0(g_getenv("CINEMAKOM_VIDEO_LAYER_SYNC"), "audio") != 0;
  GdkMonitor* monitor = gdk_display_get_monitor_at_window(gdk_display, window);
  int millihertz = monitor != NULL ? gdk_monitor_get_refresh_rate(monitor) : 0;
  if (self->display_sync && millihertz > 0) {
    gchar* fps = g_strdup_printf("%.3f", millihertz / 1000.0);
    mpv_set_option_string(handle, "display-fps-override", fps);
    mpv_set_option_string(handle, "video-sync", "display-resample");
    g_print("media_kit: VideoLayer: display sync at %s Hz.\n", fps);
    g_free(fps);
  } else {
    self->display_sync = FALSE;
    g_print("media_kit: VideoLayer: audio sync.\n");
  }

  self->size_handler = g_signal_connect(view, "size-allocate",
                                        G_CALLBACK(size_allocate_cb), self);
  update_geometry(self);
  self->thread = g_thread_new("mpv-layer", render_thread, self);
  g_print("media_kit: VideoLayer: the video is in its own subsurface.\n");
  return self;
}

void video_layer_wake(VideoLayer* self) {
  g_mutex_lock(&self->mutex);
  self->pending = TRUE;
  g_cond_signal(&self->cond);
  g_mutex_unlock(&self->mutex);
}

void video_layer_free(VideoLayer* self) {
  if (self == NULL) return;
  g_atomic_int_set(&self->stop, 1);
  video_layer_wake(self);
  g_thread_join(self->thread);
  g_signal_handler_disconnect(self->view, self->size_handler);
  eglDestroySurface(self->display, self->egl_surface);
  wl_egl_window_destroy(self->egl_window);
  wl_subsurface_destroy(self->subsurface);
  wl_surface_destroy(self->surface);
  wl_subcompositor_destroy(self->subcompositor);
  wl_display_flush(self->wl_display);
  wl_event_queue_destroy(self->queue);
  g_mutex_clear(&self->mutex);
  g_cond_clear(&self->cond);
  g_free(self);
}
