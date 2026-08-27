#include "world/actor_terrain.h"

#include <algorithm>
#include <cmath>

#include "world/diorama_mesh.h"

namespace ffa::world {

bool actor_is_on_vine(int foot_x, int foot_y, std::span<const std::uint8_t> room_tiles,
                      std::span<const Metatile> metatiles) {
    constexpr std::uint16_t kVineAttribute = 0x0800;
    if (room_tiles.size() < kRoomW * kRoomH || foot_x < 0 || foot_y < 8) return false;

    const int half_x = foot_x >> 3;
    const int half_y = (foot_y >> 3) - 1;
    const int cell_x = half_x >> 1;
    const int cell_y = half_y >> 1;
    if (cell_x < 0 || cell_x >= kRoomW || cell_y < 0 || cell_y >= kRoomH) return false;

    const std::uint8_t metatile = room_tiles[static_cast<std::size_t>(cell_y * kRoomW + cell_x)];
    return metatile < metatiles.size() && (metatiles[metatile].word() & kVineAttribute) != 0;
}

float RoomMesh::walk_height_at(float x, float z) const {
    const std::optional<float> support = terrain_layout ? terrain_layout->support_height_at(x, z) : std::nullopt;
    const int px                       = static_cast<int>(std::floor(x * kVoxelsPerCell));
    const int pz                       = static_cast<int>(std::floor(z * kVoxelsPerCell));
    if (px < 0 || pz < 0 || px >= kSurfaceW || pz >= kSurfaceH) return support.value_or(0.0f);
    const std::size_t sample = static_cast<std::size_t>(pz) * kSurfaceW + px;
    const float cached       = std::max(walk_surface[sample], model_walk_surface[sample]);
    return support ? std::max(cached, *support) : cached;
}

TerrainPoint RoomMesh::project_guest(float x, float z, bool on_vine) const {
    if (on_vine && terrain_layout) {
        if (const auto climb = terrain_layout->project_climb(x, z)) return *climb;
    }
    if (terrain_layout) {
        if (const auto support = terrain_layout->project_support(x, z)) {
            TerrainPoint projected = *support;
            projected.y            = std::max(projected.y, walk_height_at(x, z));
            return projected;
        }
    }
    float height     = walk_height_at(x, z);
    const int cell_x = static_cast<int>(std::floor(x));
    const int cell_z = static_cast<int>(std::floor(z));
    if (cell_x >= 0 && cell_z >= 0 && cell_x < kRoomW && cell_z < kRoomH) {
        const std::optional<CliffSurfaceCell>& surface = cells[cell_z * kRoomW + cell_x].surface;
        if (surface && surface->source_projected) {
            const float local_x = x - static_cast<float>(cell_x);
            const float local_z = z - static_cast<float>(cell_z);
            const float terrain = cliff_surface_height_at(*surface, local_x, local_z);
            const int px        = static_cast<int>(std::floor(x * kVoxelsPerCell));
            const int pz        = static_cast<int>(std::floor(z * kVoxelsPerCell));
            if (px >= 0 && pz >= 0 && px < kSurfaceW && pz < kSurfaceH) {
                height = std::max(terrain, model_walk_surface[static_cast<std::size_t>(pz) * kSurfaceW + px]);
            } else {
                height = terrain;
            }
            return {.x = x, .y = height, .z = z + height, .climbing = false};
        }
    }
    return {.x = x, .y = height, .z = z, .climbing = false};
}

} // namespace ffa::world
