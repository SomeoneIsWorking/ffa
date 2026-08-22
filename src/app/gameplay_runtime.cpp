#include "app/gameplay_runtime.h"

#include "gb/machine.h"

namespace ffa::app {
namespace {

// A normal horizontal scroll covers 160 pixels at four pixels per scroll update; vertical covers
// 128. Four screen widths leave room for the ROM's tile-copy stalls while remaining a finite
// assertion against a broken transition. This is a failure bound, not the transition duration.
constexpr int kTransitionSafetyFrames = 4 * gb::kScreenW;

} // namespace

const char* gameplay_mode_name(GameplayMode mode) {
    switch (mode) {
    case GameplayMode::kVanilla: return "vanilla";
    case GameplayMode::kEnhanced: return "enhanced";
    }
    return "?";
}

bool parse_gameplay_mode(std::string_view text, GameplayMode& mode) {
    if (text == "vanilla") {
        mode = GameplayMode::kVanilla;
        return true;
    }
    if (text == "enhanced") {
        mode = GameplayMode::kEnhanced;
        return true;
    }
    return false;
}

bool GameplayRuntime::advance(const RunFrame& run_frame, const ReadMainState& read_main_state, GameplayStep& result,
                              std::string& error) const {
    result = {};
    run_frame();
    ++result.guest_frames;

    if (mode_ == GameplayMode::kVanilla || !is_room_transition(read_main_state())) return true;

    result.crossed_room = true;
    while (is_room_transition(read_main_state())) {
        if (result.guest_frames >= kTransitionSafetyFrames) {
            error = "enhanced traversal did not leave the ROM room-scroll state within " +
                    std::to_string(kTransitionSafetyFrames) + " guest frames";
            return false;
        }
        run_frame();
        ++result.guest_frames;
    }
    return true;
}

} // namespace ffa::app
