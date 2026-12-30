#include "window_handle.h"

#include <gdk/gdkwayland.h>

// The call waiting for the compositor to name the window.
static FlMethodCall* waiting = nullptr;

static void answer(const char* handle) {
  if (waiting == nullptr) return;
  g_autoptr(FlMethodCall) call = waiting;
  waiting = nullptr;
  g_autoptr(FlValue) value =
      handle == nullptr ? fl_value_new_null() : fl_value_new_string(handle);
  fl_method_call_respond_success(call, value, nullptr);
}

static void exported_cb(GdkWindow* window, const char* handle,
                        gpointer user_data) {
  answer(handle);
}

static void call_cb(FlMethodChannel* channel, FlMethodCall* call,
                    gpointer user_data) {
  GdkWindow* window =
      gtk_widget_get_window(gtk_widget_get_toplevel(GTK_WIDGET(user_data)));
  const gboolean wayland = window != nullptr && GDK_IS_WAYLAND_WINDOW(window);
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "open") == 0) {
    answer(nullptr);  // One at a time: an older call gets no name.
    waiting = FL_METHOD_CALL(g_object_ref(call));
    if (!wayland || !gdk_wayland_window_export_handle(window, exported_cb,
                                                      nullptr, nullptr)) {
      answer(nullptr);
    }
  } else if (g_strcmp0(method, "close") == 0) {
    answer(nullptr);
    if (wayland) gdk_wayland_window_unexport_handle(window);
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

void window_handle_register(FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      APPLICATION_ID "/window_handle", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, call_cb, view, nullptr);
  // The channel lives as long as the view.
  g_object_set_data_full(G_OBJECT(view), "window-handle-channel", channel,
                         g_object_unref);
}
