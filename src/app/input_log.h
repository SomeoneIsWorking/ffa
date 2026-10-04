// Deterministic input recording.
//
// Two jobs, and the second is the important one:
//
//  * let a person play, so a save can be reached by hand;
//  * turn that session into a REPRODUCIBLE FIXTURE. The guest machine is deterministic, so the same
//    ROM plus the same per-frame button states replays the same run every time. That is what makes
//    "walk into this room and check the entity table" a regression test rather than an anecdote.
//
// The format is text, one line per CHANGE: `<frame> <buttons-hex>`. Text because these get diffed
// and hand-edited; change-only because a 60 Hz full log is mostly repetition.
#pragma once

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace ffa::app {

// One bit per button, in ffa::gb::Button order.
using ButtonMask = std::uint8_t;

class InputLog {
  public:
    // Records `mask` for `frame`. Only stores it when it differs from the previous state.
    void record(int frame, ButtonMask mask);

    // The buttons held on `frame`. Frames past the end of the log return the final state, so a
    // replay that outlives its recording holds still rather than reading garbage.
    ButtonMask at(int frame) const;

    bool save(const std::filesystem::path& path, std::string& error) const;
    bool load(const std::filesystem::path& path, std::string& error);

    std::size_t entries() const { return changes_.size(); }
    int last_frame() const { return changes_.empty() ? 0 : changes_.back().frame; }

  private:
    struct Change {
        int frame;
        ButtonMask mask;
    };
    std::vector<Change> changes_;
};

} // namespace ffa::app
