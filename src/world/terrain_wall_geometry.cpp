#include "world/terrain_wall_geometry.h"

#include <algorithm>
#include <cmath>
#include <cstddef>

#include "world/vox_model.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {
namespace {

// One vertical quad per segment, laid on the true segment plane: the wall follows the authored edge
// exactly instead of stair-casing through axis-aligned voxel steps. append_textured_art_patch
// splits it at atlas-tile boundaries, so every patch samples inside one 8x8 tile and the fixed
// one-metatile-per-cell texel density is preserved along edges of any length or angle.
TerrainWallStats append_wall_on_edge(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                     const TerrainFacadePoint& end, float bottom, float top,
                                     std::span<const CellArt> source_art, int source_cols, int source_rows,
                                     int source_x0, int source_y0, int source_x1, int source_y1, float shade) {
    if (source_cols <= 0 || source_rows <= 0 ||
        source_art.size() < static_cast<std::size_t>(source_cols * source_rows) || source_x0 < 0 || source_y0 < 0 ||
        source_x1 > source_cols * kVoxelsPerCell || source_y1 > source_rows * kVoxelsPerCell ||
        source_x0 >= source_x1 || source_y0 >= source_y1) {
        return {};
    }
    const float dx = end.x - start.x;
    const float dz = end.z - start.z;
    if (dx * dx + dz * dz <= 0.0f || top - bottom <= 0.0f) return {};

    const float points[4][3] = {
        {start.x, top, start.z},
        {start.x, bottom, start.z},
        {end.x, bottom, end.z},
        {end.x, top, end.z},
    };
    const float normal[3] = {-dz, 0.0f, dx};
    const int faces       = append_textured_art_patch(vertices, points, normal, source_art, source_cols, source_rows,
                                                      source_x0, source_y0, source_x1, source_y1, shade);
    return {.faces = faces, .vertices = faces * 6, .texture_columns = source_cols, .texture_rows = source_rows};
}

} // namespace

TerrainWallStats append_terrain_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                     const TerrainFacadePoint& end, float bottom, float top,
                                     std::span<const CellArt> source_art, int source_cols, int source_rows,
                                     float shade) {
    return append_wall_on_edge(vertices, start, end, bottom, top, source_art, source_cols, source_rows, 0, 0,
                               source_cols * kVoxelsPerCell, source_rows * kVoxelsPerCell, shade);
}

TerrainWallStats append_repeating_terrain_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                               const TerrainFacadePoint& end, float bottom, float top,
                                               const CellArt& source_art, float shade) {
    const float length = std::sqrt((end.x - start.x) * (end.x - start.x) + (end.z - start.z) * (end.z - start.z));
    const float height = top - bottom;
    if (length <= 0.0f || height <= 0.0f) return {};

    const int source_width  = static_cast<int>(std::lround(length * static_cast<float>(kVoxelsPerCell)));
    const int source_height = static_cast<int>(std::lround(height * static_cast<float>(kVoxelsPerCell)));
    const int source_cols   = (source_width + kVoxelsPerCell - 1) / kVoxelsPerCell;
    const int source_rows   = (source_height + kVoxelsPerCell - 1) / kVoxelsPerCell;
    const std::vector<CellArt> repeated_art(static_cast<std::size_t>(source_cols * source_rows), source_art);
    return append_wall_on_edge(vertices, start, end, bottom, top, repeated_art, source_cols, source_rows, 0, 0,
                               source_width, source_height, shade);
}

} // namespace ffa::world
