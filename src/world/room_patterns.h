// Pattern-based shallow voxel synthesis over the connected Game Boy map plane.
//
// Evaluates spatial neighborhoods (such as horizontal art followed by a cliff face) to add
// tile-scale forms without turning source-picture contour depth into geographic elevation.
#pragma once

#include <cstdint>
#include <span>
#include <string>

#include "world/rom_data.h"
#include "world/room_scenes.h"

namespace ffa::world {

enum class TerrainClass : std::uint8_t {
    kUnknown,
    kWalkableGround, // Grass, dirt, paths, sand
    kWater,          // Water ripples / lake / ocean
    kVine,           // Climbable vine on cliff wall ($0b)
    kTree,           // Conifer ($37), broadleaf ($47), etc.
    kBush,           // Small bushes ($35, $36)
    kCliffWall,      // North-facing cliff drop ($51, etc.)
    kCliffCornerW,   // West cliff corner / shoulder ($41, etc.)
    kCliffCornerE,   // East cliff corner / shoulder ($42, etc.)
    kCliffShadow,    // Baked 2D top-down shadow ($69, $6e)
    kBarrels,        // Barrels ($4f)
    kFence,          // Fence / palisade ($5d, $5e)
};

// Classifies a metatile index for a given map/tileset into a semantic terrain type.
TerrainClass classify_metatile(int map, std::uint8_t metatile);

// Every hand-woven model name used by pattern synthesis.
std::vector<std::string> pattern_model_names();

// Derives a complete RoomScene for a room using spatial patterns over its 10x8 metatile grid.
// `rom` supplies the north-neighbour row at a room seam so one connected contour does not reset.
RoomScene synthesize_room_scene(int map, int room_x, int room_y, std::span<const std::uint8_t> room_tiles,
                                const RomData* rom = nullptr);

} // namespace ffa::world
