#pragma once

#include <span>
#include <vector>

#include "world/diorama_mesh.h"
#include "world/terrain_layout.h"

namespace ffa::world {

struct TerrainFacadeGeometryStats {
    int backdrops         = 0;
    int backdrop_cells    = 0;
    int facades           = 0;
    int segments          = 0;
    int source_cells      = 0;
    int vertices          = 0;
    int diagonal_segments = 0;
};

// The parser has already proved every source rectangle lies inside the caller's complete 10x8
// room-art span. Paths emit 1/16-cell voxel staircases; per-column paths preserve each source column
// across a turn, with one source texel sampled per exposed voxel face.
TerrainFacadeGeometryStats append_terrain_facades(std::vector<Vertex>& vertices, const TerrainLayout& layout,
                                                  std::span<const CellArt> art, float shade);

} // namespace ffa::world
