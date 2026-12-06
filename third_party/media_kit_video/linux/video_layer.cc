// Cinemakom (docs/PLAYER_PERF.md): see video_layer.h.
//
// Flutter 3.50 draws a Wayland window's content into a subsurface of the
// window (fl_view_renderer_subsurface.cc), cleared to transparent each frame,
// and paints its background colour on the window underneath. Our subsurface
// goes between the two (place_above the parent: just above the window, below
// its other subsurfaces), so the video shows wherever Flutter draws nothing.
// It takes no input, and its render thread presents mpv's frames itself.
//
// How the thread times them (V2): it draws a frame as soon as mpv hands it
// over (up to a frame's length ahead of its target time) and waits for the
// GPU to finish it; frame_schedule.h picks the refresh to show it on; it
// commits the frame a lead before that refresh (swap interval 0), asks
// wp_presentation when it was shown, and moves the refresh grid and the
// lead by the answer. If frames keep coming too late for their refresh,
// every frame is shown a refresh (or two) later instead (the scheduler's
// delay). Without wp_presentation it commits at the target
// time, as plain mpv does. The prototype's two other ways (mpv blocking
// until the target, then a swap that waits for the frame callback; and
// display-resample) hitched 17-34 times in 21 s on the laptop, against 0
// for this (docs/PLAYER_PERF.md §6), and are gone.

#include "include/media_kit_video/video_layer.h"

#include <gdk/gdkwayland.h>
#include <poll.h>
#include <time.h>
#include <wayland-client.h>
#include <wayland-egl.h>

#include <cmath>
#include <cstring>
#include <vector>

#include <epoxy/gl.h>

#include "frame_schedule.h"
#include "mpv/render_gl.h"
#include "protocols/presentation-time-client-protocol.h"

struct Feedback;

// What the layer saw, logged every kStatsFrames presented frames.
struct Stats {
  int presented = 0;
  int discarded = 0;
  int held[13] = {0};  // refreshes a frame stayed: 0..11, 12 = 12 or more
  int hitches = 0;    // held other than the floor or ceiling of its length
  int late = 0;       // shown a refresh or more after the one picked
  int early = 0;      // shown a refresh or more before it
  int pushed = 0;     // ready too late for the refresh nearest its target:
                      // shown on a later one
  int64_t jitter_max = 0;  // a target's distance from the smoothed one
  int64_t gpu_max = 0;     // drawing a frame, until the GPU finished it
};

static constexpr int kStatsFrames = 240;

// The lead that worked and its display's refresh period, kept for the next
// video of this run of the app.
static gint64 saved_lead = 0;
static gint64 saved_lead_period = 0;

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
  struct wp_presentation* presentation;
  clockid_t present_clock;
  struct wl_surface* surface;
  struct wl_subsurface* subsurface;
  struct wl_egl_window* egl_window;
  gulong size_handler;
  gboolean trace;  // CINEMAKOM_VIDEO_LAYER_TRACE=1: a line a frame
  // The view's size (logical pixels) and scale, from the GTK thread.
  gint width, height, scale;  // atomic
  // Wakes the render thread: a frame is due, or the size changed.
  GMutex mutex;
  GCond cond;
  gboolean pending;
  gboolean redraw;  // atomic: render even without a new frame (resized)
  gint stop;        // atomic
  GThread* thread;
  // The scheduling state, used on the render thread only (and by
  // video_layer_free once it has stopped).
  frame_schedule::Scheduler* scheduler;
  frame_schedule::Lead* lead;
  int64_t lead_period;  // the period |lead| was made for
  std::vector<Feedback*>* feedback;
  Stats stats;
  // The last presented frame: its refresh counter and time, its target, and
  // its run (frames of different runs aren't compared).
  uint64_t last_seq;
  int64_t last_shown;
  int64_t last_target;
  int last_run;
  int run;
  int64_t trace_last_target;
  int64_t trace_count;
};

// A commit waiting for its presentation feedback.
struct Feedback {
  VideoLayer* layer;
  struct wp_presentation_feedback* proxy;
  int64_t intended;  // the refresh picked, 0 if none (a redraw, no grid)
  int64_t target;    // the frame's target, 0 if none
  int run;
};

static int64_t clock_ns(clockid_t clock) {
  struct timespec ts;
  clock_gettime(clock, &ts);
  return static_cast<int64_t>(ts.tv_sec) * 1000000000 + ts.tv_nsec;
}

static int64_t mono_ns() { return clock_ns(CLOCK_MONOTONIC); }

gboolean video_layer_wanted() {
  return g_strcmp0(g_getenv("CINEMAKOM_VIDEO_LAYER"), "1") == 0 &&
         GDK_IS_WAYLAND_DISPLAY(gdk_display_get_default());
}

static void presentation_clock_id(void* data,
                                  struct wp_presentation*,
                                  uint32_t clock) {
  ((VideoLayer*)data)->present_clock = (clockid_t)clock;
}

static const struct wp_presentation_listener presentation_listener = {
    presentation_clock_id,
};

static void registry_global(void* data,
                            struct wl_registry* registry,
                            uint32_t name,
                            const char* interface,
                            uint32_t version) {
  VideoLayer* self = (VideoLayer*)data;
  if (strcmp(interface, wl_subcompositor_interface.name) == 0) {
    self->subcompositor = (struct wl_subcompositor*)wl_registry_bind(
        registry, name, &wl_subcompositor_interface, 1);
  } else if (strcmp(interface, wp_presentation_interface.name) == 0) {
    self->presentation = (struct wp_presentation*)wl_registry_bind(
        registry, name, &wp_presentation_interface, 1);
    wp_presentation_add_listener(self->presentation, &presentation_listener,
                                 self);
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

static void log_stats(VideoLayer* self) {
  Stats& s = self->stats;
  GString* held = g_string_new(NULL);
  for (int i = 0; i < 13; i++) {
    if (s.held[i] == 0) continue;
    g_string_append_printf(held, "%s%d%s: %d", held->len > 0 ? ", " : "", i,
                           i == 12 ? "+" : "", s.held[i]);
  }
  char* hwdec = mpv_get_property_string(self->handle, "hwdec-current");
  g_print(
      "media_kit: VideoLayer: %d frames presented: held {%s}, hitches %d, "
      "late %d, early %d, pushed %d, discarded %d; refresh %.3f ms, "
      "lead %.2f ms, delay %.2f ms, jitter max %.2f ms, GPU max %.2f ms, "
      "hwdec %s.\n",
      s.presented, held->str, s.hitches, s.late, s.early, s.pushed,
      s.discarded, self->scheduler->grid().period / 1e6,
      self->lead->value() / 1e6, self->scheduler->delay() / 1e6,
      s.jitter_max / 1e6, s.gpu_max / 1e6,
      hwdec != NULL ? hwdec : "-");
  mpv_free(hwdec);
  g_string_free(held, TRUE);
  s = Stats();
}

// A lead for this refresh period: the last video's, if it had the same, or
// half a refresh.
static void set_lead_period(VideoLayer* self, int64_t period) {
  // Within 1 %: the same display (some report a few ns either way).
  auto same = [](int64_t a, int64_t b) { return std::llabs(a - b) * 100 < b; };
  if (period <= 0 || (self->lead_period > 0 && same(period, self->lead_period))) {
    return;
  }
  const int64_t initial =
      saved_lead_period > 0 && same(period, saved_lead_period) ? saved_lead : 0;
  *self->lead = frame_schedule::Lead::for_period(period, initial);
  self->lead_period = period;
}

static void forget_feedback(Feedback* fb) {
  std::vector<Feedback*>* list = fb->layer->feedback;
  for (size_t i = 0; i < list->size(); i++) {
    if ((*list)[i] == fb) {
      list->erase(list->begin() + i);
      break;
    }
  }
  wp_presentation_feedback_destroy(fb->proxy);
  delete fb;
}

static void feedback_sync_output(void*,
                                 struct wp_presentation_feedback*,
                                 struct wl_output*) {}

static void feedback_presented(void* data,
                               struct wp_presentation_feedback*,
                               uint32_t tv_sec_hi,
                               uint32_t tv_sec_lo,
                               uint32_t tv_nsec,
                               uint32_t refresh,
                               uint32_t seq_hi,
                               uint32_t seq_lo,
                               uint32_t) {
  Feedback* fb = (Feedback*)data;
  VideoLayer* self = fb->layer;
  int64_t shown = static_cast<int64_t>(
                      (static_cast<uint64_t>(tv_sec_hi) << 32) | tv_sec_lo) *
                      1000000000 +
                  tv_nsec;
  if (self->present_clock != CLOCK_MONOTONIC) {
    shown += mono_ns() - clock_ns(self->present_clock);
  }
  const uint64_t seq = (static_cast<uint64_t>(seq_hi) << 32) | seq_lo;
  const int64_t period = refresh;
  if (period > 0) {
    self->scheduler->set_grid(shown, period);
    set_lead_period(self, period);
  }
  Stats& s = self->stats;
  s.presented++;
  if (fb->intended > 0) {
    const int result = self->lead->on_presented(fb->intended, shown, period);
    if (result > 0) s.late++;
    if (result < 0) s.early++;
  }
  // How many refreshes the last frame stayed, against its length.
  if (fb->target > 0 && self->last_target > 0 && fb->run == self->last_run &&
      period > 0) {
    int64_t held;
    if (seq != 0 && self->last_seq != 0) {
      held = static_cast<int64_t>(seq - self->last_seq);
    } else {
      held = std::llround(static_cast<double>(shown - self->last_shown) /
                          static_cast<double>(period));
    }
    s.held[CLAMP(held, 0, 12)]++;
    const double length = static_cast<double>(fb->target - self->last_target) /
                          static_cast<double>(period);
    const int64_t lo = static_cast<int64_t>(std::floor(length + 0.02));
    const int64_t hi = static_cast<int64_t>(std::ceil(length - 0.02));
    if (held != lo && held != hi) s.hitches++;
  }
  self->last_seq = seq;
  self->last_shown = shown;
  self->last_target = fb->target;
  self->last_run = fb->run;
  forget_feedback(fb);
  if (s.presented >= kStatsFrames) log_stats(self);
}

static void feedback_discarded(void* data, struct wp_presentation_feedback*) {
  Feedback* fb = (Feedback*)data;
  fb->layer->stats.discarded++;
  forget_feedback(fb);
}

static const struct wp_presentation_feedback_listener feedback_listener = {
    feedback_sync_output,
    feedback_presented,
    feedback_discarded,
};

// Handles the presentation feedback that has arrived, without waiting. GDK's
// thread reads the same socket; the prepare/read protocol shares it.
static void dispatch_feedback(VideoLayer* self) {
  if (self->presentation == NULL) return;
  while (wl_display_prepare_read_queue(self->wl_display, self->queue) != 0) {
    wl_display_dispatch_queue_pending(self->wl_display, self->queue);
  }
  wl_display_flush(self->wl_display);
  struct pollfd fd = {wl_display_get_fd(self->wl_display), POLLIN, 0};
  if (poll(&fd, 1, 0) > 0) {
    wl_display_read_events(self->wl_display);
  } else {
    wl_display_cancel_read(self->wl_display);
  }
  wl_display_dispatch_queue_pending(self->wl_display, self->queue);
}

// Sleeps until |deadline| (CLOCK_MONOTONIC), or until the layer stops. A
// wake doesn't end it: the frame waits for its refresh either way.
static void sleep_until(VideoLayer* self, int64_t deadline) {
  g_mutex_lock(&self->mutex);
  while (!g_atomic_int_get(&self->stop)) {
    const int64_t now = mono_ns();
    if (now >= deadline) break;
    g_cond_wait_until(&self->cond, &self->mutex,
                      g_get_monotonic_time() + (deadline - now) / 1000);
  }
  g_mutex_unlock(&self->mutex);
}

// Waits for a wake (a frame, a resize), at most 100 ms.
static void wait_for_wake(VideoLayer* self) {
  g_mutex_lock(&self->mutex);
  if (!self->pending && !g_atomic_int_get(&self->stop)) {
    g_cond_wait_until(&self->cond, &self->mutex,
                      g_get_monotonic_time() + 100 * G_TIME_SPAN_MILLISECOND);
  }
  self->pending = FALSE;
  g_mutex_unlock(&self->mutex);
}

// The frame's target time on CLOCK_MONOTONIC, or 0. libmpv documents it in
// mpv_get_time_us()'s unit, but since mpv 0.37 (nanosecond timers) it gives
// nanoseconds; both are accepted.
static int64_t frame_target(VideoLayer* self,
                            const mpv_render_frame_info& info) {
  if (!(info.flags & MPV_RENDER_FRAME_INFO_PRESENT) ||
      (info.flags &
       (MPV_RENDER_FRAME_INFO_REDRAW | MPV_RENDER_FRAME_INFO_REPEAT)) ||
      info.target_time <= 0) {
    return 0;
  }
  const int64_t mpv_now = mpv_get_time_ns(self->handle);
  const int64_t now = mono_ns();
  int64_t target = info.target_time;
  if (std::llabs(target - mpv_now) > 30000000000LL) {
    if (std::llabs(target - mpv_now / 1000) > 30000000LL) return 0;
    target *= 1000;
  }
  return target - mpv_now + now;
}

// Draws mpv's next frame into the surface's back buffer, opaque, without
// waiting for its target time.
static void draw(VideoLayer* self, gint width, gint height, gint scale) {
  mpv_opengl_fbo fbo{0, width * scale, height * scale, 0};
  int flip_y = 1;
  int block = 0;
  mpv_render_param params[] = {
      {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
      {MPV_RENDER_PARAM_FLIP_Y, &flip_y},
      {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
      {MPV_RENDER_PARAM_INVALID, NULL},
  };
  mpv_render_context_render(self->render_context, params);
  // The surface has alpha, which mpv leaves at 0: the compositor would show
  // the window under it. Make every pixel opaque, colours untouched.
  glBindFramebuffer(GL_FRAMEBUFFER, 0);
  glViewport(0, 0, width * scale, height * scale);
  glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_TRUE);
  glClearColor(0, 0, 0, 1);
  glClear(GL_COLOR_BUFFER_BIT);
  glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
}

static void swap(VideoLayer* self) {
  if (!eglSwapBuffers(self->display, self->egl_surface)) {
    g_printerr("media_kit: VideoLayer: swap failed: 0x%x\n", eglGetError());
  }
  mpv_render_context_report_swap(self->render_context);
}

// A frame: draw now, show on the refresh picked.
static void present(VideoLayer* self, gboolean new_frame, gint width,
                    gint height, gint scale) {
  mpv_render_frame_info info{};
  int64_t target = 0;
  if (new_frame) {
    mpv_render_param param = {MPV_RENDER_PARAM_NEXT_FRAME_INFO, &info};
    if (mpv_render_context_get_info(self->render_context, param) >= 0) {
      target = frame_target(self, info);
    }
  }
  const int64_t started = mono_ns();
  draw(self, width, height, scale);
  glFinish();
  const int64_t drawn = mono_ns();
  Stats& s = self->stats;
  s.gpu_max = MAX(s.gpu_max, drawn - started);
  dispatch_feedback(self);

  int64_t intended = 0;
  if (target > 0) {
    frame_schedule::Scheduler* scheduler = self->scheduler;
    const gboolean grid = scheduler->grid().known() && self->presentation;
    const int64_t lead = self->lead->value();
    const int64_t now = mono_ns();
    if (grid) {
      intended = scheduler->pick(target, now + lead);
      s.jitter_max =
          MAX(s.jitter_max, std::llabs(target - scheduler->smoothed()));
      if (scheduler->pushed()) s.pushed++;
      sleep_until(self, intended - lead);
    } else {
      // No refresh times: at the target, as plain mpv does.
      sleep_until(self, target);
    }
  } else {
    // A redraw, a seek's first frame, a resize: now, and a new run.
    self->scheduler->reset();
    self->run++;
  }
  if (g_atomic_int_get(&self->stop)) return;
  if (self->trace && target > 0) {
    // ms: how early the frame came (before its target), since the last
    // target, drawing, the refresh picked against the target, the commit
    // against its plan, and the lead.
    const int64_t committed = mono_ns();
    g_print("media_kit: VideoLayer: trace %" G_GINT64_FORMAT
            " early %.2f gap %.2f draw %.2f refresh %+.2f commit %+.2f "
            "lead %.2f delay %.2f\n",
            self->trace_count++, (target - started) / 1e6,
            self->trace_last_target > 0
                ? (target - self->trace_last_target) / 1e6
                : 0.0,
            (drawn - started) / 1e6,
            intended > 0 ? (intended - target) / 1e6 : 0.0,
            intended > 0 ? (committed - (intended - self->lead->value())) / 1e6
                         : 0.0,
            self->lead->value() / 1e6, self->scheduler->delay() / 1e6);
    self->trace_last_target = target;
  }
  if (self->presentation != NULL) {
    Feedback* fb = new Feedback{self, NULL, intended, target, self->run};
    fb->proxy = wp_presentation_feedback(self->presentation, self->surface);
    wp_presentation_feedback_add_listener(fb->proxy, &feedback_listener, fb);
    self->feedback->push_back(fb);
  }
  swap(self);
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
  // The commit goes out when the thread swaps: the thread does the waiting.
  eglSwapInterval(self->display, 0);
  gint width = 0, height = 0, scale = 0;
  while (!g_atomic_int_get(&self->stop)) {
    gint w = g_atomic_int_get(&self->width);
    gint h = g_atomic_int_get(&self->height);
    gint sc = g_atomic_int_get(&self->scale);
    if (w != width || h != height || sc != scale) {
      wl_egl_window_resize(self->egl_window, w * sc, h * sc, 0, 0);
      wl_surface_set_buffer_scale(self->surface, sc);
      width = w, height = h, scale = sc;
    }
    uint64_t flags = mpv_render_context_update(self->render_context);
    gboolean redraw = g_atomic_int_compare_and_exchange(&self->redraw, 1, 0);
    gboolean new_frame = (flags & MPV_RENDER_UPDATE_FRAME) != 0;
    if (!new_frame && !redraw) {
      dispatch_feedback(self);
      wait_for_wake(self);
      continue;
    }
    present(self, new_frame, width, height, scale);
  }
  eglMakeCurrent(self->display, EGL_NO_SURFACE, EGL_NO_SURFACE,
                 EGL_NO_CONTEXT);
  return NULL;
}

static void free_wayland(VideoLayer* self) {
  if (self->presentation != NULL) wp_presentation_destroy(self->presentation);
  if (self->subcompositor != NULL) {
    wl_subcompositor_destroy(self->subcompositor);
  }
  wl_event_queue_destroy(self->queue);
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
  self->present_clock = CLOCK_MONOTONIC;
  g_mutex_init(&self->mutex);
  g_cond_init(&self->cond);

  // wl_subcompositor and wp_presentation, on a queue of our own so GDK's
  // events aren't touched. The second roundtrip brings the clock's id.
  self->queue = wl_display_create_queue(self->wl_display);
  struct wl_display* wrapped =
      (struct wl_display*)wl_proxy_create_wrapper(self->wl_display);
  wl_proxy_set_queue((struct wl_proxy*)wrapped, self->queue);
  struct wl_registry* registry = wl_display_get_registry(wrapped);
  wl_proxy_wrapper_destroy(wrapped);
  wl_registry_add_listener(registry, &registry_listener, self);
  wl_display_roundtrip_queue(self->wl_display, self->queue);
  wl_display_roundtrip_queue(self->wl_display, self->queue);
  wl_registry_destroy(registry);
  if (self->subcompositor == NULL) {
    g_printerr("media_kit: VideoLayer: no wl_subcompositor.\n");
    free_wayland(self);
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
    free_wayland(self);
    g_free(self);
    return NULL;
  }

  self->trace = g_strcmp0(g_getenv("CINEMAKOM_VIDEO_LAYER_TRACE"), "1") == 0;
  GdkMonitor* monitor = gdk_display_get_monitor_at_window(gdk_display, window);
  int millihertz = monitor != NULL ? gdk_monitor_get_refresh_rate(monitor) : 0;
  g_print("media_kit: VideoLayer: scheduled presentation (%s).\n",
          self->presentation != NULL ? "wp_presentation"
                                     : "no wp_presentation: at the target");

  // The lead is made again for the period the first feedback reports
  // (set_lead_period); until then, half GTK's refresh.
  const int64_t period =
      millihertz > 0 ? static_cast<int64_t>(1e12 / millihertz) : 16666667;
  self->scheduler = new frame_schedule::Scheduler();
  self->lead = new frame_schedule::Lead(frame_schedule::Lead::for_period(period));
  self->feedback = new std::vector<Feedback*>();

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
  if (self->stats.presented > 0) {
    log_stats(self);
  }
  if (self->lead_period > 0) {
    saved_lead = self->lead->value();
    saved_lead_period = self->lead_period;
  }
  while (!self->feedback->empty()) forget_feedback(self->feedback->back());
  delete self->feedback;
  delete self->lead;
  delete self->scheduler;
  eglDestroySurface(self->display, self->egl_surface);
  wl_egl_window_destroy(self->egl_window);
  wl_subsurface_destroy(self->subsurface);
  wl_surface_destroy(self->surface);
  free_wayland(self);
  wl_display_flush(self->wl_display);
  g_mutex_clear(&self->mutex);
  g_cond_clear(&self->cond);
  g_free(self);
}
