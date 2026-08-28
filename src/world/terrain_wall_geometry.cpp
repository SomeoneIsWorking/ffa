#include "world/terrain_wall_geometry.h"

#include <algorithm>
#include <cmath>
#include <cstddef>

#include "world/vox_model.h"
#include "world/voxel_scale.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {
namespace {

// Terrain walls are rendered as vertical faces of the shared 1/16-cell lattice. The authored
// contour chooses the staircase and the source-art block still chooses each face's atlas texel;
// no second terrain scale or interpolated diagonal surface is introduced here.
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

    constexpr float voxel  = kWorldVoxelSize;
    const int y0           = static_cast<int>(std::floor(bottom / voxel));
    const int y1           = static_cast<int>(std::ceil(top / voxel));
    const float min_x      = std::floor(std::min(start.x, end.x) / voxel) * voxel;
    const float max_x      = std::ceil(std::max(start.x, end.x) / voxel) * voxel;
    const float min_z      = std::floor(std::min(start.z, end.z) / voxel) * voxel;
    const float max_z      = std::ceil(std::max(start.z, end.z) / voxel) * voxel;
    const bool x_major     = std::abs(dx) >= std::abs(dz);
    const int path_steps   = x_major ? static_cast<int>(std::ceil((max_x - min_x) / voxel))
                                     : static_cast<int>(std::ceil((max_z - min_z) / voxel));
    const int height_steps = y1 - y0;
    if (path_steps <= 0 || height_steps <= 0) return {};

    const int source_width  = source_x1 - source_x0;
    const int source_height = source_y1 - source_y0;
    int faces               = 0;
    for (int path = 0; path < path_steps; ++path) {
        const float midpoint = (static_cast<float>(path) + 0.5f) / static_cast<float>(path_steps);
        const float sample_x = std::lerp(start.x, end.x, midpoint);
        const float sample_z = std::lerp(start.z, end.z, midpoint);
        float points[4][3];
        float normal[3];
        if (x_major) {
            const float x0 = min_x + static_cast<float>(path) * voxel;
            const float x1 = x0 + voxel;
            const float z  = std::round(sample_z / voxel) * voxel;
            points[0][0]   = x0;
            points[0][1]   = 0.0f;
            points[0][2]   = z;
            points[1][0]   = x0;
            points[1][1]   = 0.0f;
            points[1][2]   = z;
            points[2][0]   = x1;
            points[2][1]   = 0.0f;
            points[2][2]   = z;
            points[3][0]   = x1;
            points[3][1]   = 0.0f;
            points[3][2]   = z;
            normal[0]      = 0.0f;
            normal[1]      = 0.0f;
            normal[2]      = dx < 0.0f ? -1.0f : 1.0f;
        } else {
            const float z0 = min_z + static_cast<float>(path) * voxel;
            const float z1 = z0 + voxel;
            const float x  = std::round(sample_x / voxel) * voxel;
            points[0][0]   = x;
            points[0][1]   = 0.0f;
            points[0][2]   = z0;
            points[1][0]   = x;
            points[1][1]   = 0.0f;
            points[1][2]   = z0;
            points[2][0]   = x;
            points[2][1]   = 0.0f;
            points[2][2]   = z1;
            points[3][0]   = x;
            points[3][1]   = 0.0f;
            points[3][2]   = z1;
            normal[0]      = dz < 0.0f ? 1.0f : -1.0f;
            normal[1]      = 0.0f;
            normal[2]      = 0.0f;
        }

        const int source_path = (x_major ? dx : dz) < 0.0f ? path_steps - 1 - path : path;
        const int source_px   = source_x0 + std::min(source_width - 1, source_path * source_width / path_steps);
        for (int height = 0; height < height_steps; ++height) {
            const int source_py  = source_y0 + std::min(source_height - 1, height * source_height / height_steps);
            const float world_y0 = static_cast<float>(y0 + height) * voxel;
            const float world_y1 = world_y0 + voxel;
            points[0][1]         = world_y1;
            points[3][1]         = world_y1;
            points[1][1]         = world_y0;
            points[2][1]         = world_y0;
            const int emitted =
                append_textured_art_patch(vertices, points, normal, source_art, source_cols, source_rows, source_px,
                                          source_py, source_px + 1, source_py + 1, shade);
            faces += emitted;
        }
    }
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
