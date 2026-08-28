// Terrain wall surfaces along authored contour edges.
//
// Authored support/facade paths remain the shape authority. This module emits the visible surface
// of the shared 1/16-cell terrain voxel lattice, painting it from the caller's source-art block at
// the fixed density of one metatile per world cell.
#pragma once

#include <span>
#include <vector>

#include "world/diorama_mesh.h"
#include "world/terrain_layout.h"

namespace ffa::world {

struct TerrainWallStats {
    int faces           = 0;
    int vertices        = 0;
    int texture_columns = 0;
    int texture_rows    = 0;
};

// One fitted facade segment: the caller's whole source block maps across the segment, so each
// source column paints exactly the path interval the facade gives it.
TerrainWallStats append_terrain_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                     const TerrainFacadePoint& end, float bottom, float top,
                                     std::span<const CellArt> source_art, int source_cols, int source_rows,
                                     float shade);

// Paints a closure wall at the source art's natural one-metatile-per-cell scale, repeated along the
// segment's true length. Partial cells clip the repeated picture instead of fitting it to the edge,
// so long or fractional contour spans never stretch one metatile across the whole wall.
TerrainWallStats append_repeating_terrain_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                               const TerrainFacadePoint& end, float bottom, float top,
                                               const CellArt& source_art, float shade);

} // namespace ffa::world
