// Catches native crashes and freezes with Sentry's library, for the crash
// reports (docs/CRASHES.md §6.10). It only writes files in the app's state
// folder: Dart (desktop_reports.dart) filters and sends them at the next
// start, if the build has an address and the person hasn't turned reports
// off.
#ifndef RUNNER_CRASH_CATCHER_H_
#define RUNNER_CRASH_CATCHER_H_

// Opens the start record and starts catching. Once, before GTK. Whether the
// recovery screen should open instead of the app: its last two starts ended
// badly. [try_again]: the person pressed Try again there.
bool crash_catcher_start(bool try_again);

// The start gets to [step].
void crash_catcher_step(const char* step);

// This start's record, for Dart; empty when there's none.
const char* crash_catcher_record_path();

// A normal end.
void crash_catcher_stop();

#endif  // RUNNER_CRASH_CATCHER_H_
