#pragma once

#include <cstdint>

namespace ffa::world {

enum class TerrainClass : std::uint8_t {
    kUnknown,
    kWalkableGround,
    kWater,
    kVine,
    kTree,
    kBush,
    kCliffWall,
    kCliffCornerW,
    kCliffCornerE,
    kCliffShadow,
    kBarrels,
    kFence,
};

TerrainClass classify_metatile(int map, std::uint8_t metatile);
bool terrain_is_cliff_face(TerrainClass terrain);

// These pictures explicitly depict a traversable incline. Ordinary ground beside a cliff never
// becomes a slope by inference.
bool is_explicit_slope_metatile(int map, std::uint8_t metatile);

} // namespace ffa::world
