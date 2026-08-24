#include "world/terrain_voxel_wall.h"

#include <algorithm>
#include <cmath>
#include <cstddef>

#include "world/vox_model.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {
namespace {

int to_voxel(float value) { return static_cast<int>(std::lround(value * static_cast<float>(kTerrainVoxelsPerCell))); }

struct QuantizedWall {
    int x;
    int z;
    int x_steps;
    int z_steps;
    int horizontal;
    int bottom;
    int vertical;
    int step_x;
    int step_z;
};

QuantizedWall quantize_wall(const TerrainFacadePoint& start, const TerrainFacadePoint& end, float bottom, float top) {
    const int x            = to_voxel(start.x);
    const int z            = to_voxel(start.z);
    const int delta_x      = to_voxel(end.x) - x;
    const int delta_z      = to_voxel(end.z) - z;
    const int x_steps      = std::abs(delta_x);
    const int z_steps      = std::abs(delta_z);
    const int bottom_voxel = to_voxel(bottom);
    return {.x          = x,
            .z          = z,
            .x_steps    = x_steps,
            .z_steps    = z_steps,
            .horizontal = x_steps + z_steps,
            .bottom     = bottom_voxel,
            .vertical   = to_voxel(top) - bottom_voxel,
            .step_x     = (delta_x > 0) - (delta_x < 0),
            .step_z     = (delta_z > 0) - (delta_z < 0)};
}

int push_face(std::vector<Vertex>& vertices, int x0, int z0, int x1, int z1, int y0, int y1,
              std::span<const CellArt> source_art, int source_cols, int source_rows, int source_x0, int source_y0,
              int source_x1, int source_y1, float shade) {
    constexpr float kScale   = 1.0f / static_cast<float>(kTerrainVoxelsPerCell);
    const float fx0          = static_cast<float>(x0) * kScale;
    const float fz0          = static_cast<float>(z0) * kScale;
    const float fx1          = static_cast<float>(x1) * kScale;
    const float fz1          = static_cast<float>(z1) * kScale;
    const float fy0          = static_cast<float>(y0) * kScale;
    const float fy1          = static_cast<float>(y1) * kScale;
    const float dx           = fx1 - fx0;
    const float dz           = fz1 - fz0;
    const float normal[3]    = {-dz * static_cast<float>(kTerrainVoxelsPerCell), 0.0f,
                                dx * static_cast<float>(kTerrainVoxelsPerCell)};
    const float points[4][3] = {
        {fx0, fy1, fz0},
        {fx0, fy0, fz0},
        {fx1, fy0, fz1},
        {fx1, fy1, fz1},
    };
    return append_textured_art_patch(vertices, points, normal, source_art, source_cols, source_rows, source_x0,
                                     source_y0, source_x1, source_y1, shade) *
           6;
}

TerrainVoxelWallStats append_quantized_wall(std::vector<Vertex>& vertices, const QuantizedWall& wall,
                                            std::span<const CellArt> source_art, int source_cols, int source_rows,
                                            int source_width, int source_height, float shade) {
    TerrainVoxelWallStats stats;
    if (source_cols <= 0 || source_rows <= 0 || source_width <= 0 || source_height <= 0 ||
        source_width > source_cols * kVoxelsPerCell || source_height > source_rows * kVoxelsPerCell ||
        source_art.size() < static_cast<std::size_t>(source_cols * source_rows) || wall.horizontal <= 0 ||
        wall.vertical <= 0) {
        return stats;
    }
    stats.texture_columns = source_cols;
    stats.texture_rows    = source_rows;

    int x       = wall.x;
    int z       = wall.z;
    int taken_x = 0;
    int taken_z = 0;
    for (int face_xz = 0; face_xz < wall.horizontal; ++face_xz) {
        const bool advance_x =
            taken_z >= wall.z_steps ||
            (taken_x < wall.x_steps && (2 * taken_x + 1) * wall.z_steps <= (2 * taken_z + 1) * wall.x_steps);
        const int next_x = x + (advance_x ? wall.step_x : 0);
        const int next_z = z + (advance_x ? 0 : wall.step_z);
        if (advance_x) ++taken_x;
        else ++taken_z;

        const int source_x0 = face_xz * source_width / wall.horizontal;
        const int source_x1 = std::max(source_x0 + 1, (face_xz + 1) * source_width / wall.horizontal);
        for (int face_y = 0; face_y < wall.vertical; ++face_y) {
            const int source_y0 = (wall.vertical - 1 - face_y) * source_height / wall.vertical;
            const int source_y1 = std::max(source_y0 + 1, (wall.vertical - face_y) * source_height / wall.vertical);
            stats.vertices +=
                push_face(vertices, x, z, next_x, next_z, wall.bottom + face_y, wall.bottom + face_y + 1, source_art,
                          source_cols, source_rows, source_x0, source_y0, source_x1, source_y1, shade);
            ++stats.faces;
        }
        x = next_x;
        z = next_z;
    }
    return stats;
}

} // namespace

TerrainVoxelWallStats append_terrain_voxel_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                                const TerrainFacadePoint& end, float bottom, float top,
                                                std::span<const CellArt> source_art, int source_cols, int source_rows,
                                                float shade) {
    const QuantizedWall wall = quantize_wall(start, end, bottom, top);
    const int artwork_width  = source_cols * kVoxelsPerCell;
    const int artwork_height = source_rows * kVoxelsPerCell;
    return append_quantized_wall(vertices, wall, source_art, source_cols, source_rows, artwork_width, artwork_height,
                                 shade);
}

TerrainVoxelWallStats append_repeating_terrain_voxel_wall(std::vector<Vertex>& vertices,
                                                          const TerrainFacadePoint& start,
                                                          const TerrainFacadePoint& end, float bottom, float top,
                                                          const CellArt& source_art, float shade) {
    const QuantizedWall wall = quantize_wall(start, end, bottom, top);
    if (wall.horizontal <= 0 || wall.vertical <= 0) return {};

    static_assert(kVoxelsPerCell % kTerrainVoxelsPerCell == 0);
    constexpr int kPixelsPerTerrainVoxel = kVoxelsPerCell / kTerrainVoxelsPerCell;
    const int source_width               = std::max(wall.x_steps, wall.z_steps) * kPixelsPerTerrainVoxel;
    const int source_height              = wall.vertical * kPixelsPerTerrainVoxel;
    const int source_cols                = (source_width + kVoxelsPerCell - 1) / kVoxelsPerCell;
    const int source_rows                = (source_height + kVoxelsPerCell - 1) / kVoxelsPerCell;
    const std::vector<CellArt> repeated_art(static_cast<std::size_t>(source_cols * source_rows), source_art);
    return append_quantized_wall(vertices, wall, repeated_art, source_cols, source_rows, source_width, source_height,
                                 shade);
}

} // namespace ffa::world
