// The start record and the recovery screen's rule (docs/CRASHES.md §5.2,
// §6.10). Run by tool/test_native.sh.
#include "../start_record.h"

#include <cstdio>
#include <sstream>

using cinemakom::NeedsRecovery;
using cinemakom::Start;
using cinemakom::StartRecord;

static int failures = 0;
#define CHECK(what)                                      \
  do {                                                   \
    if (!(what)) {                                       \
      printf("FAILED line %d: %s\n", __LINE__, #what);   \
      failures++;                                        \
    }                                                    \
  } while (0)

static Start Read(const char* text) {
  std::istringstream in(text);
  return Start::Parse(in);
}

int main() {
  const Start good = Read(
      "1000 version 1+1\n1000 step process\n1100 step home\n31000 step "
      "healthy\n90000 died native\n");
  const Start crashed = Read("1000 version 1+1\n1000 step engine\n1001 died native\n");
  const Start failed = Read(
      "1000 version 1+1\n1000 step dart\n1001 failed StateError\n\t#0 main\n");
  const Start frozen = Read("1000 version 1+1\n1000 step home\n9000 hang began\n");
  const Start thawed = Read(
      "1000 version 1+1\n1000 step home\n9000 hang began\n12000 hang ended\n");
  const Start closed = Read("1000 version 1+1\n1000 step home\n");
  const Start recovery = Read("1000 version 1+1\n1000 step process\n1001 step recovery\n");
  const Start broken_recovery = Read(
      "1000 version 1+1\n1001 step recovery\n1002 died native\n");

  // A crash after 30 s of running well isn't a bad start.
  CHECK(!good.WentBadly());
  CHECK(crashed.WentBadly());
  CHECK(failed.WentBadly());
  CHECK(frozen.WentBadly());
  CHECK(!thawed.WentBadly());
  CHECK(!closed.WentBadly());
  CHECK(recovery.IsNotAStart());
  // One that crashed counts, as a start that wasn't bad: or it would come
  // back for ever.
  CHECK(!broken_recovery.IsNotAStart() && !broken_recovery.WentBadly());

  CHECK(NeedsRecovery({crashed, failed}, "1+1", 5000));
  CHECK(NeedsRecovery({good, frozen, crashed}, "1+1", 5000));
  CHECK(!NeedsRecovery({crashed}, "1+1", 5000));
  CHECK(!NeedsRecovery({crashed, closed}, "1+1", 5000));
  CHECK(!NeedsRecovery({crashed, crashed, good}, "1+1", 5000));
  CHECK(!NeedsRecovery({crashed, broken_recovery}, "1+1", 5000));
  // An update, or a day, starts the count again.
  CHECK(!NeedsRecovery({crashed, crashed}, "1+2", 5000));
  CHECK(!NeedsRecovery({crashed, crashed}, "1+1", 2 * 86400000LL));
  // Cut short, or not ours.
  CHECK(!Read("").WentBadly());
  CHECK(!Read("\n\t\nabc\n12 \n1x step home\n12 died").WentBadly());

  namespace fs = std::filesystem;
  char dir[] = "/tmp/start-record-XXXXXX";
  CHECK(mkdtemp(dir) != nullptr);
  const std::string starts = std::string(dir) + "/state/starts";
  for (int i = 1; i <= 9; i++) {
    std::vector<Start> earlier;
    const StartRecord record = StartRecord::Open(starts, "1+1", &earlier);
    CHECK(record.path() == starts + "/" + std::to_string(i) + ".txt");
    record.Write("step", "engine");
    if (i > 7) record.Write("died", "native");
    CHECK(earlier.size() == std::min(static_cast<size_t>(i - 1), StartRecord::kKept));
    CHECK(NeedsRecovery(earlier, "1+1", cinemakom::NowMs()) == false);
  }
  CHECK(std::distance(fs::directory_iterator(starts), fs::directory_iterator()) ==
        static_cast<long>(StartRecord::kKept));
  {
    std::ofstream(starts + "/notes.txt") << "1 step x\n";
    std::vector<Start> earlier;
    const StartRecord record = StartRecord::Open(starts, "1+1", &earlier);
    CHECK(NeedsRecovery(earlier, "1+1", cinemakom::NowMs()));
    record.Write("step", "recovery");
  }
  {
    // The recovery screen was closed: it comes again, and its record goes.
    std::vector<Start> earlier;
    StartRecord::Open(starts, "1+1", &earlier);
    CHECK(NeedsRecovery(earlier, "1+1", cinemakom::NowMs()));
    CHECK(!fs::exists(starts + "/10.txt"));
    CHECK(fs::exists(starts + "/notes.txt"));
  }
  fs::remove_all(dir);

  // Nowhere to write: the start goes on.
  std::vector<Start> none;
  StartRecord::Open("/proc/nowhere", "1+1", &none).Write("step", "engine");
  CHECK(none.empty());

  printf(failures == 0 ? "start record: ok\n" : "start record: %d failed\n",
         failures);
  return failures == 0 ? 0 : 1;
}
