// The Game Boy's measured display cadence.
#pragma once

namespace ffa::game {

// Rounding this to 60 drifts about four frames per minute against the original game.
inline constexpr double kDmgFrameSeconds = 1.0 / 59.727500569606;

} // namespace ffa::game
