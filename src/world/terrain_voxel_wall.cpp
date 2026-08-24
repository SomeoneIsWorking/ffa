#include "world/terrain_voxel_wall.h"

#include <algorithm>
#include <cmath>
#include <cstddef>

#include "world/vox_model.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {
namespace {

int to_voxel(float value) { return static_cast<int>(std::lround(value * static_cast<float>(kTerrainVoxelsPerCell))); }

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

} // namespace

TerrainVoxelWallStats append_terrain_voxel_wall(std::vector<Vertex>& vertices, const TerrainFacadePoint& start,
                                                const TerrainFacadePoint& end, float bottom, float top,
                                                std::span<const CellArt> source_art, int source_cols, int source_rows,
                                                float shade) {
    TerrainVoxelWallStats stats;
    if (source_cols <= 0 || source_rows <= 0 ||
        source_art.size() < static_cast<std::size_t>(source_cols * source_rows)) {
        return stats;
    }

    int x                    = to_voxel(start.x);
    int z                    = to_voxel(start.z);
    const int target_x       = to_voxel(end.x);
    const int target_z       = to_voxel(end.z);
    const int delta_x        = target_x - x;
    const int delta_z        = target_z - z;
    const int x_steps        = std::abs(delta_x);
    const int z_steps        = std::abs(delta_z);
    const int horizontal     = x_steps + z_steps;
    const int bottom_voxel   = to_voxel(bottom);
    const int top_voxel      = to_voxel(top);
    const int vertical       = top_voxel - bottom_voxel;
    const int step_x         = (delta_x > 0) - (delta_x < 0);
    const int step_z         = (delta_z > 0) - (delta_z < 0);
    const int artwork_width  = source_cols * kVoxelsPerCell;
    const int artwork_height = source_rows * kVoxelsPerCell;
    if (horizontal <= 0 || vertical <= 0) return stats;

    int taken_x = 0;
    int taken_z = 0;
    for (int face_xz = 0; face_xz < horizontal; ++face_xz) {
        const bool advance_x =
            taken_z >= z_steps || (taken_x < x_steps && (2 * taken_x + 1) * z_steps <= (2 * taken_z + 1) * x_steps);
        const int next_x = x + (advance_x ? step_x : 0);
        const int next_z = z + (advance_x ? 0 : step_z);
        if (advance_x) ++taken_x;
        else ++taken_z;

        const int source_x0 = face_xz * artwork_width / horizontal;
        const int source_x1 = std::max(source_x0 + 1, (face_xz + 1) * artwork_width / horizontal);
        for (int face_y = 0; face_y < vertical; ++face_y) {
            const int source_y0 = (vertical - 1 - face_y) * artwork_height / vertical;
            const int source_y1 = std::max(source_y0 + 1, (vertical - face_y) * artwork_height / vertical);
            stats.vertices +=
                push_face(vertices, x, z, next_x, next_z, bottom_voxel + face_y, bottom_voxel + face_y + 1, source_art,
                          source_cols, source_rows, source_x0, source_y0, source_x1, source_y1, shade);
            ++stats.faces;
        }
        x = next_x;
        z = next_z;
    }
    return stats;
}

} // namespace ffa::world
