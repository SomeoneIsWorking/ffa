// Reusable object-pattern synthesis composed with the connected Game Boy world embedding.
#pragma once

#include <cstdint>
#include <span>
#include <string>

#include "world/cliff_embedding.h"
#include "world/outdoor_terrain.h"
#include "world/room_scenes.h"

namespace ffa::world {

// Every hand-woven model name used by pattern synthesis.
std::vector<std::string> pattern_model_names();

// Derives a complete RoomScene using a map-global plateau embedding. When `exact` is supplied, its
// object placements remain authoritative and the connected surface profiles are composed beneath
// them. A null embedding leaves the source picture flat; room-local height inference is forbidden.
RoomScene synthesize_room_scene(int map, int room_x, int room_y, std::span<const std::uint8_t> room_tiles,
                                const CliffEmbedding* embedding = nullptr, const RoomScene* exact = nullptr);

} // namespace ffa::world
