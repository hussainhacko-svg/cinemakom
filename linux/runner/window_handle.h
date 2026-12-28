#ifndef RUNNER_WINDOW_HANDLE_H_
#define RUNNER_WINDOW_HANDLE_H_

#include <flutter_linux/flutter_linux.h>

// Names the app's window to another program (Wayland's xdg-foreign), so the
// desktop's file picker opens over it. Used by
// lib/core/platform/portal_file_dialogs.dart: `open` answers with the handle,
// or null where the compositor has none, and `close` takes it back.
void window_handle_register(FlView* view);

#endif  // RUNNER_WINDOW_HANDLE_H_
