// Presses keys in KWin, which has no wtype: kde-keys <evdev code>...
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "fake-input.h"

static struct org_kde_kwin_fake_input* input;

static void Found(void* d, struct wl_registry* r, uint32_t name,
                  const char* interface, uint32_t version) {
  (void)d;
  if (strcmp(interface, org_kde_kwin_fake_input_interface.name) == 0) {
    input = wl_registry_bind(r, name, &org_kde_kwin_fake_input_interface,
                             version < 4 ? version : 4);
  }
}
static void Gone(void* d, struct wl_registry* r, uint32_t name) {
  (void)d, (void)r, (void)name;
}

int main(int argc, char** argv) {
  const struct wl_registry_listener listener = {Found, Gone};
  struct wl_display* display = wl_display_connect(NULL);
  if (!display) return 1;
  wl_registry_add_listener(wl_display_get_registry(display), &listener, NULL);
  wl_display_roundtrip(display);
  if (!input) {
    fprintf(stderr, "KWin has no fake input\n");
    return 1;
  }
  org_kde_kwin_fake_input_authenticate(input, "test", "test");
  wl_display_roundtrip(display);
  for (int i = 1; i < argc; i++) {
    for (int down = 1; down >= 0; down--) {
      usleep(100000);
      org_kde_kwin_fake_input_keyboard_key(input, (uint32_t)atoi(argv[i]),
                                           (uint32_t)down);
      wl_display_roundtrip(display);
    }
  }
  return 0;
}
