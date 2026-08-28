// Maps the game's semantic actor baseline onto enhanced-world terrain.
#pragma once

#include <cstdint>
#include <span>

#include "world/rom_data.h"
#include "world/voxel_scale.h"

namespace ffa::world {

// setFrameForObject samples the metatile one 8px row above an actor's baseline and tests attribute
// bit $0800 before selecting the climbing pose. Keep that native predicate separate from geometric
// climb corridors: an ordinary actor may overlap a vine in the source picture while standing on
// the terrace behind it.
bool actor_is_on_vine(int foot_x, int foot_y, std::span<const std::uint8_t> room_tiles,
                      std::span<const Metatile> metatiles);

} // namespace ffa::world
