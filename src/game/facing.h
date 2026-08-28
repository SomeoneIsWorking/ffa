// Direction values shared by FFA state adapters and presentation.
#pragma once

#include <cstdint>

namespace ffa::game {

// Facing bits from entity offset 0. This remains a bit field rather than an enum class because the
// original game can store more than one bit. Guest-state decoding owns the byte; presentation only
// consumes the four proven single-direction values.
enum Facing : std::uint8_t { kEast = 1, kWest = 2, kNorth = 4, kSouth = 8 };

} // namespace ffa::game
