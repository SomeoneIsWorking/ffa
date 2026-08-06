#include "app/input_log.h"

#include <algorithm>
#include <charconv>
#include <fstream>
#include <format>

#include "lucent/log.h"

namespace ffa::app {

void InputLog::record(int frame, ButtonMask mask) {
    if (!changes_.empty() && changes_.back().mask == mask) return;
    changes_.push_back({frame, mask});
}

ButtonMask InputLog::at(int frame) const {
    if (changes_.empty()) return 0;
    // Last change at or before `frame`.
    auto it = std::upper_bound(changes_.begin(), changes_.end(), frame,
                               [](int f, const Change& c) { return f < c.frame; });
    if (it == changes_.begin()) return 0;
    return std::prev(it)->mask;
}

bool InputLog::save(const std::filesystem::path& path, std::string& error) const {
    if (path.has_parent_path()) {
        std::error_code ec;
        std::filesystem::create_directories(path.parent_path(), ec);
    }
    std::ofstream out(path);
    if (!out) {
        error = std::format("cannot write {}", path.string());
        return false;
    }
    out << "# ffa input log — <frame> <buttons-hex>\n";
    out << "# bits: 0 right, 1 left, 2 up, 3 down, 4 A, 5 B, 6 select, 7 start\n";
    for (const auto& c : changes_) out << c.frame << ' ' << std::format("{:02x}", c.mask) << '\n';
    if (!out) {
        error = std::format("write to {} failed", path.string());
        return false;
    }
    return true;
}

bool InputLog::load(const std::filesystem::path& path, std::string& error) {
    std::ifstream in(path);
    if (!in) {
        error = std::format("cannot read input log {}", path.string());
        return false;
    }
    changes_.clear();

    std::size_t lines = 0, rejected = 0;
    std::string line;
    while (std::getline(in, line)) {
        ++lines;
        std::string_view s = line;
        while (!s.empty() && (s.front() == ' ' || s.front() == '\t')) s.remove_prefix(1);
        if (s.empty() || s.front() == '#') continue;

        const auto sep = s.find_first_of(" \t");
        if (sep == std::string_view::npos) {
            ++rejected;
            continue;
        }
        int frame = 0;
        unsigned mask = 0;
        const auto f = s.substr(0, sep);
        auto rest = s.substr(sep + 1);
        while (!rest.empty() && (rest.front() == ' ' || rest.front() == '\t')) rest.remove_prefix(1);
        if (std::from_chars(f.data(), f.data() + f.size(), frame).ec != std::errc{} ||
            std::from_chars(rest.data(), rest.data() + rest.size(), mask, 16).ec != std::errc{}) {
            ++rejected;
            continue;
        }
        changes_.push_back({frame, static_cast<ButtonMask>(mask)});
    }

    // A log that parsed to nothing is an error, not an empty replay: silently pressing no buttons
    // for the whole run looks exactly like a recording of someone doing nothing.
    if (changes_.empty()) {
        error = std::format("{}: {} line(s) read, no usable input entries", path.string(), lines);
        return false;
    }
    if (rejected) {
        lucent::warn("input", "{}: {} malformed line(s) ignored", path.string(), rejected);
    }
    // Frames must be non-decreasing or `at()`'s binary search is meaningless.
    if (!std::is_sorted(changes_.begin(), changes_.end(),
                        [](const Change& a, const Change& b) { return a.frame < b.frame; })) {
        error = std::format("{}: frame numbers are not in ascending order", path.string());
        changes_.clear();
        return false;
    }

    lucent::info("input", "{}: {} change(s), last at frame {}", path.filename().string(),
                 changes_.size(), last_frame());
    return true;
}

}  // namespace ffa::app
