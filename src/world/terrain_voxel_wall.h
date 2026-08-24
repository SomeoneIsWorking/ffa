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
    int faces           = 0;
    int vertices        = 0;
    int texture_columns = 0;
    int texture_rows    = 0;
};

TerrainVoxelWallStats append_terrain_voxel_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                                const TerrainFacadePoint& end, float bottom, float top,
                                                std::span<const CellArt> source_art, int source_cols, int source_rows,
                                                float shade);

// Paints a closure wall at the source art's natural one-metatile-per-cell scale. Partial cells clip
// the repeated picture instead of fitting it to the edge, so long or fractional contour spans never
// stretch one metatile across the whole wall.
TerrainVoxelWallStats append_repeating_terrain_voxel_wall(std::vector<Vertex>& vertices,
                                                          const TerrainFacadePoint& start,
                                                          const TerrainFacadePoint& end, float bottom, float top,
                                                          const CellArt& source_art, float shade);

} // namespace ffa::world
