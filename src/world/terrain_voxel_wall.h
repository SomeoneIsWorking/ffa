// Voxel-sized terrain wall surfaces.
//
// Authored support/facade paths remain the shape authority. This module only turns one path into a
// coarse staircase and paints every exposed voxel face from the caller's source-art block.
#pragma once

#include <span>
#include <vector>

#include "world/diorama_mesh.h"
#include "world/terrain_layout.h"

namespace ffa::world {

inline constexpr int kTerrainVoxelsPerCell = 4;

struct TerrainVoxelWallStats {
    int faces    = 0;
    int vertices = 0;
};

TerrainVoxelWallStats append_terrain_voxel_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                                const TerrainFacadePoint& end, float bottom, float top,
                                                std::span<const CellArt> source_art, int source_cols, int source_rows,
                                                float shade);

} // namespace ffa::world
