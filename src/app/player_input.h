// Shared physical player input, independent of either game-state implementation.
#pragma once

namespace ffa::app {

struct PlayerInput {
    bool right  = false;
    bool left   = false;
    bool up     = false;
    bool down   = false;
    bool a      = false;
    bool b      = false;
    bool select = false;
    bool start  = false;
};

// Polls the keyboard and the first connected gamepad. Key ownership lives here so the embedded
// oracle and standalone native session cannot drift onto different controls.
PlayerInput poll_player_input();

} // namespace ffa::app
