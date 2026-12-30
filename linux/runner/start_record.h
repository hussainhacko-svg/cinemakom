// What one start of the app got through, in a small file (docs/CRASHES.md
// §5.1, §6.10), so the next start can tell where the last one ended. The same
// format as Android's (StartRecord.kt, which explains it): one line each, the
// time in ms, a word, and what it's about.
//
// This side opens the file, writes the steps up to the plugins and what the
// crash catcher sees, and decides whether the recovery screen opens. Dart
// (start_record.dart) writes the rest, and reads the files for the reports.
//
// Only the standard library: linux/runner/test/start_record_test.cc runs it
// without GTK. Nothing here throws: the record must never be what breaks the
// start.
#ifndef RUNNER_START_RECORD_H_
#define RUNNER_START_RECORD_H_

#include <fcntl.h>
#include <time.h>
#include <unistd.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace cinemakom {

inline int64_t NowMs() {
  timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  return static_cast<int64_t>(t.tv_sec) * 1000 + t.tv_nsec / 1000000;
}

// A start read back: as much of it as the recovery screen's rule needs.
struct Start {
  std::string version;
  std::string last_step;
  std::optional<int64_t> started_at;
  bool healthy = false;  // ran well for 30 s
  bool failed = false;   // Dart's main() did, or a crash was caught
  bool hung = false;     // froze, and never came back

  // The recovery screen, left as it was: the starts before it still count.
  bool IsNotAStart() const { return last_step == "recovery" && !failed; }

  // A crash, a freeze or a failed main() before the app had run well for
  // 30 s. Not the recovery screen's own: it would come back for ever.
  bool WentBadly() const {
    return (failed || hung) && !healthy && last_step != "recovery";
  }

  static Start Parse(std::istream& lines) {
    Start s;
    std::string line;
    while (std::getline(lines, line)) {
      // A trace's line, or one cut short by the app's death.
      if (line.empty() || line[0] == '\t') continue;
      const size_t a = line.find(' ');
      const size_t b = a == std::string::npos ? a : line.find(' ', a + 1);
      if (b == std::string::npos) continue;
      char* end = nullptr;
      const int64_t time = std::strtoll(line.c_str(), &end, 10);
      if (end != line.c_str() + a) continue;
      const std::string word = line.substr(a + 1, b - a - 1);
      const std::string about = line.substr(b + 1);
      if (!s.started_at) s.started_at = time;
      if (word == "version") {
        s.version = about;
      } else if (word == "step") {
        s.last_step = about;
        if (about == "healthy") s.healthy = true;
      } else if (word == "failed" || word == "died") {
        s.failed = true;
      } else if (word == "hang") {
        s.hung = about == "began";
      }
    }
    return s;
  }
};

// The app's last two starts ended badly, today and in this version.
inline bool NeedsRecovery(const std::vector<Start>& starts,
                          const std::string& version, int64_t now) {
  constexpr int64_t kDay = 24 * 3600000LL;
  if (starts.size() < 2) return false;
  return std::all_of(starts.end() - 2, starts.end(), [&](const Start& s) {
    return s.WentBadly() && s.version == version && s.started_at &&
           std::llabs(now - *s.started_at) <= kDay;
  });
}

class StartRecord {
 public:
  // Files kept, this start's included.
  static constexpr size_t kKept = 6;

  // This start's record in [dir], and the ones before it, oldest first.
  // Files are numbered: a clock can be wrong, so a time can't order them.
  static StartRecord Open(const std::string& dir, const std::string& version,
                          std::vector<Start>* earlier) {
    namespace fs = std::filesystem;
    StartRecord record;
    std::error_code e;
    fs::create_directories(dir, e);
    fs::permissions(dir, fs::perms::owner_all, e);
    std::vector<std::pair<int, fs::path>> files;
    for (fs::directory_iterator it(dir, e), end; !e && it != end;
         it.increment(e)) {
      const std::string stem = it->path().stem().string();
      if (it->path().extension() != ".txt" || stem.empty() || stem.size() > 9 ||
          stem.find_first_not_of("0123456789") != std::string::npos) {
        continue;
      }
      files.emplace_back(std::atoi(stem.c_str()), it->path());
    }
    std::sort(files.begin(), files.end());
    const int next = files.empty() ? 1 : files.back().first + 1;
    std::vector<fs::path> seen;
    for (const auto& [number, path] : files) {
      std::ifstream in(path);
      const Start start = Start::Parse(in);
      if (start.IsNotAStart()) {
        fs::remove(path, e);
        continue;
      }
      seen.push_back(path);
      earlier->push_back(start);
    }
    for (size_t i = 0; i + kKept - 1 < seen.size(); i++) fs::remove(seen[i], e);
    record.path_ = dir + "/" + std::to_string(next) + ".txt";
    record.fd_ = open(record.path_.c_str(),
                      O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
    record.Write("version", version.c_str());
    return record;
  }

  // Safe while the app is crashing: no memory is asked for, and the line
  // goes to the system at once (not forced to the disk: it outlives the app,
  // not a power cut).
  void Write(const char* kind, const char* about) const {
    if (fd_ < 0) return;
    char line[256];
    const int n = snprintf(line, sizeof line, "%lld %s %s\n",
                           static_cast<long long>(NowMs()), kind, about);
    if (n <= 0) return;
    const size_t size = std::min(static_cast<size_t>(n), sizeof line - 1);
    if (write(fd_, line, size) < 0) return;
  }

  const std::string& path() const { return path_; }

 private:
  std::string path_;
  int fd_ = -1;
};

}  // namespace cinemakom

#endif  // RUNNER_START_RECORD_H_
