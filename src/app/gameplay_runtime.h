// Chooses who owns the presented gameplay cadence.
//
// Vanilla presents every Game Boy frame. Enhanced treats the ROM's room-scroll states as an
// implementation detail: once an edge crossing starts, it advances the guest to the first
// non-scroll state before returning a frame to the host. The ROM still owns combat, scripts and
// room loading; the host owns the fact that a connected world has no screen-scroll pause.
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>

namespace ffa::app {

enum class GameplayMode : std::uint8_t { kVanilla, kEnhanced };

const char* gameplay_mode_name(GameplayMode mode);
bool parse_gameplay_mode(std::string_view text, GameplayMode& mode);

struct GameplayStep {
    int guest_frames  = 0;
    bool crossed_room = false;
};

class GameplayRuntime {
  public:
    using RunFrame      = std::function<void()>;
    using ReadMainState = std::function<std::uint8_t()>;

    explicit GameplayRuntime(GameplayMode mode) : mode_(mode) {}

    GameplayMode mode() const { return mode_; }

    // Runs one presented gameplay step. `error` is filled only if the guest remains in a room
    // transition beyond a defensible safety bound; returning a half-transition as a normal frame
    // would violate enhanced mode's contract.
    bool advance(const RunFrame& run_frame, const ReadMainState& read_main_state, GameplayStep& result,
                 std::string& error) const;

    // wMainGameState indices 8..11 dispatch to gameStateScrollLeft/Right/Down/Up in the
    // byte-identical disassembly's bank01 player-state jump table.
    static bool is_room_transition(std::uint8_t main_state) { return main_state >= 0x08 && main_state <= 0x0B; }

  private:
    GameplayMode mode_;
};

} // namespace ffa::app
