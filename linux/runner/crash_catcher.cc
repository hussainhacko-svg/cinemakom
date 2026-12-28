#include "crash_catcher.h"

#include <glib.h>
#include <sentry.h>
#include <signal.h>

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "start_record.h"

namespace {

cinemakom::StartRecord g_record;
bool g_catching = false;
std::atomic<bool> g_hung{false};
std::atomic<unsigned> g_beats{0};

// Where Sentry's library hands over what it caught, ready to be sent: kept
// for Dart instead. One that waits for the next start (a crash) comes here
// as this one begins.
void Keep(sentry_envelope_t* envelope, void* state) {
  static std::atomic<int> number{0};
  const std::string path =
      *static_cast<std::string*>(state) + "/" +
      std::to_string(cinemakom::NowMs()) + "-" + std::to_string(++number);
  // Dart reads only whole files.
  if (sentry_envelope_write_to_file(envelope, (path + ".new").c_str()) == 0) {
    rename((path + ".new").c_str(), (path + ".envelope").c_str());
  }
  sentry_envelope_free(envelope);
}

// The app is dying: no locks, no memory.
sentry_value_t OnCrash(const sentry_ucontext_t*, sentry_value_t event,
                       sentry_hint_t*, void*) {
  g_record.Write("died", "native");
  return event;
}

// Everything else the library catches is a freeze. Runs on its own thread, so
// it can look again: an app that was stopped (Ctrl+Z, a frozen session) looks
// frozen as it goes on, and answers at once.
sentry_value_t OnHang(sentry_value_t event, sentry_hint_t*, void*) {
  const unsigned beats = g_beats;
  // Longer than from one heartbeat to the next: the last may have just been.
  for (int i = 0; i < 30; i++) {
    g_usleep(G_USEC_PER_SEC / 10);
    if (g_beats == beats) continue;
    sentry_value_decref(event);
    return sentry_value_new_null();
  }
  g_hung = true;
  g_record.Write("hang", "began");
  return event;
}

// The main thread still answers. Dart and GTK both run on it.
gboolean Heartbeat(gpointer) {
  sentry_app_hang_heartbeat();
  g_beats++;
  if (g_hung.exchange(false)) g_record.Write("hang", "ended");
  return G_SOURCE_CONTINUE;
}

// `$XDG_STATE_HOME/<id>`, as in app_dirs.dart.
std::string StateDir() {
  return std::string(g_get_user_state_dir()) + "/" + APPLICATION_ID;
}

#ifdef CRASH_TEST
// `CINEMAKOM_CRASH=engine:signal`, as in crash_test.dart.
void TestAt(const char* step) {
  const char* wanted = std::getenv("CINEMAKOM_CRASH");
  const size_t n = std::strlen(step);
  if (wanted == nullptr || std::strncmp(wanted, step, n) != 0 ||
      wanted[n] != ':') {
    return;
  }
  if (std::strcmp(wanted + n + 1, "signal") == 0) raise(SIGSEGV);
  if (std::strcmp(wanted + n + 1, "abort") == 0) abort();
  if (std::strcmp(wanted + n + 1, "kill") == 0) raise(SIGKILL);
}
#endif

}  // namespace

bool crash_catcher_start(bool try_again) {
  const std::string state = StateDir();
  std::vector<cinemakom::Start> earlier;
  g_record = cinemakom::StartRecord::Open(state + "/starts", FLUTTER_VERSION,
                                          &earlier);
  const bool recovery =
      !try_again && cinemakom::NeedsRecovery(earlier, FLUTTER_VERSION,
                                             cinemakom::NowMs());

  static std::string caught = state + "/crashes";
  std::error_code e;
  std::filesystem::create_directories(caught, e);
  std::filesystem::permissions(caught, std::filesystem::perms::owner_all, e);

  sentry_options_t* o = sentry_options_new();
  // Never called: without an address the library catches nothing.
  sentry_options_set_dsn(o, "https://nowhere@localhost/1");
  sentry_options_set_database_path(o, (caught + "/sentry").c_str());
  sentry_options_set_release(o, FLUTTER_VERSION);
  sentry_options_set_auto_session_tracking(o, 0);
  sentry_options_set_max_breadcrumbs(o, 0);
  sentry_options_set_on_crash(o, OnCrash, nullptr);
  sentry_options_set_before_send(o, OnHang, nullptr);
  sentry_transport_t* keep = sentry_transport_new(Keep);
  sentry_transport_set_state(keep, &caught);
  sentry_options_set_transport(o, keep);
#ifdef NDEBUG
  // Not while debugging: a breakpoint is a freeze.
  sentry_options_set_enable_app_hang_tracking(o, 1);
  sentry_options_set_app_hang_timeout(o, 8000);
#endif
  g_catching = sentry_init(o) == 0;
  if (g_catching) {
    Heartbeat(nullptr);
    g_timeout_add_seconds(2, Heartbeat, nullptr);
  }
  crash_catcher_step("process");
  return recovery;
}

void crash_catcher_step(const char* step) {
  g_record.Write("step", step);
#ifdef CRASH_TEST
  TestAt(step);
#endif
}

const char* crash_catcher_record_path() { return g_record.path().c_str(); }

void crash_catcher_stop() {
  if (g_catching) sentry_close();
  g_catching = false;
}
