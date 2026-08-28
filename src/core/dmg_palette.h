// Shared DMG two-bit palette presentation.
#pragma once

#include <array>
#include <cstdint>

namespace ffa::core {

// Converts one Game Boy palette register into four RGB triples using the project's established LCD
// presentation. The mapping byte selects a two-bit shade independently for colour indices 0..3.
std::array<float, 12> dmg_palette_rgb(std::uint8_t mapping);

} // namespace ffa::core
