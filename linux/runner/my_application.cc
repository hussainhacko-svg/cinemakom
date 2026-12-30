#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <unistd.h>

#include "crash_catcher.h"
#include "flutter/generated_plugin_registrant.h"
#include "window_handle.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // The app's last two starts ended badly: the recovery screen opens
  // instead (docs/CRASHES.md §6.10).
  gboolean recovery;
  FlMethodChannel* recovery_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The recovery screen's Try again: this process starts over as a new one.
// In its place and not beside it: the AppImage stays mounted for this
// process, and only one Cinemakom may run.
static void try_again_cb(FlMethodChannel* channel, FlMethodCall* call,
                         gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(call), "tryAgain") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  crash_catcher_stop();
  g_setenv("CINEMAKOM_TRY_AGAIN", "1", TRUE);
  g_unsetenv("FLUTTER_LINUX_RENDERER");
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) execl(exe, exe, nullptr);
  // It couldn't: closed, a person can open it themselves.
  _exit(1);
}

// Implements GApplication::activate. In release builds the app is unique
// (see my_application_new): launching it again activates this process,
// which brings its window to the front instead of opening a second one.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GList* windows = gtk_application_get_windows(GTK_APPLICATION(application));
  if (windows != nullptr) {
    gtk_window_present(GTK_WINDOW(windows->data));
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "Cinemakom");

  // Window icon (docs/DESIGN.md §7), shipped as a Flutter asset in the bundle.
  // Installed builds also get hicolor icons from linux/packaging/.
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* dir = g_path_get_dirname(exe);
    g_autofree gchar* icon = g_build_filename(
        dir, "data", "flutter_assets", "assets", "brand", "app_icon_256.png",
        nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }

  crash_catcher_step(self->recovery ? "recovery" : "engine");
  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);
  // Drawing without the graphics card is Skia's: Impeller's text ends the app.
  if (self->recovery) fl_dart_project_set_enable_impeller(project, FALSE);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  if (self->recovery) {
    // A plugin may be what crashes, and this screen needs none.
    g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
    self->recovery_channel = fl_method_channel_new(
        fl_engine_get_binary_messenger(fl_view_get_engine(view)),
        APPLICATION_ID "/recovery", FL_METHOD_CODEC(codec));
    fl_method_channel_set_method_call_handler(self->recovery_channel,
                                              try_again_cb, self, nullptr);
  } else {
    crash_catcher_step("plugins");
    fl_register_plugins(FL_PLUGIN_REGISTRY(view));
    window_handle_register(view);
  }

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Only the first Cinemakom gets here, not one that hands over to it, and
  // GTK isn't up yet.
  const gboolean try_again = g_getenv("CINEMAKOM_TRY_AGAIN") != nullptr;
  g_unsetenv("CINEMAKOM_TRY_AGAIN");
  self->recovery = crash_catcher_start(try_again);
  // Drawn without the graphics card: its driver may be what crashes.
  if (self->recovery) g_setenv("FLUTTER_LINUX_RENDERER", "software", TRUE);

  g_autoptr(GStrvBuilder) arguments = g_strv_builder_new();
  g_strv_builder_add_many(
      arguments,
      g_strconcat("--start-record=", crash_catcher_record_path(), nullptr),
      self->recovery ? "--recovery" : "--no-recovery", nullptr);
  g_strv_builder_addv(arguments, const_cast<const char**>(
                                     self->dart_entrypoint_arguments));
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  self->dart_entrypoint_arguments = g_strv_builder_end(arguments);

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  crash_catcher_stop();

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->recovery_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  // One instance per user in release builds (docs/PACKAGING.md §3): two
  // would run two download engines on one library. Debug builds stay
  // non-unique, so `flutter run` and the integration tests start even
  // while the installed app is open.
#if defined(NDEBUG) && GLIB_CHECK_VERSION(2, 74, 0)
  const GApplicationFlags flags = G_APPLICATION_DEFAULT_FLAGS;
#elif defined(NDEBUG)
  const GApplicationFlags flags = G_APPLICATION_FLAGS_NONE;
#else
  const GApplicationFlags flags = G_APPLICATION_NON_UNIQUE;
#endif
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     flags, nullptr));
}
