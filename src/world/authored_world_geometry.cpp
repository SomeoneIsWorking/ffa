#include "world/authored_world_geometry.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace ffa::world {

AuthoredWorldGeometry::AuthoredWorldGeometry(int map, std::uint32_t width, std::uint32_t height,
                                             TerrainLayoutLibrary layouts)
    : map_(static_cast<std::uint32_t>(map)), width_(width), height_(height), layouts_(std::move(layouts)) {}

std::optional<NativeWorldRoom> AuthoredWorldGeometry::room_coordinates_at(float world_x, float world_z) const {
    if (!std::isfinite(world_x) || !std::isfinite(world_z) || world_x < 0.0f || world_z < 0.0f) return std::nullopt;
    const auto room_x = static_cast<std::uint32_t>(world_x / kRoomW);
    const auto room_y = static_cast<std::uint32_t>(world_z / kRoomH);
    if (room_x >= width_ || room_y >= height_) return std::nullopt;
    return NativeWorldRoom{static_cast<std::uint16_t>(room_x), static_cast<std::uint16_t>(room_y)};
}

const TerrainLayout* AuthoredWorldGeometry::layout_at(float world_x, float world_z) const {
    const auto room = room_coordinates_at(world_x, world_z);
    if (!room) return nullptr;
    return layouts_.find(static_cast<int>(map_), room->x, room->y);
}

std::optional<float> AuthoredWorldGeometry::authored_floor(float world_x, float world_z, float max_y) const {
    const TerrainLayout* layout = layout_at(world_x, world_z);
    if (layout == nullptr) return std::nullopt;
    const float local_x = world_x - static_cast<float>(static_cast<int>(world_x / kRoomW) * kRoomW);
    const float local_z = world_z - static_cast<float>(static_cast<int>(world_z / kRoomH) * kRoomH);

    std::optional<float> best;
    for (const TerrainSupport& support : layout->supports()) {
        const bool inside =
            support.source_projected ? support.contains(local_x, local_z) : support.contains_world(local_x, local_z);
        if (inside && support.level <= max_y && (!best || support.level > *best)) best = support.level;
    }
    return best;
}

std::optional<float> AuthoredWorldGeometry::floor_below(float world_x, float world_z, float max_y,
                                                        std::uint32_t mask) const {
    if ((mask & kNativeFloorMask) == 0U || !room_coordinates_at(world_x, world_z) || !std::isfinite(max_y))
        return std::nullopt;
    std::optional<float> best;
    if (0.0f <= max_y) best = 0.0f;
    if (const auto authored = authored_floor(world_x, world_z, max_y); authored && (!best || *authored > *best))
        best = authored;

    const TerrainLayout* layout = layout_at(world_x, world_z);
    if (layout == nullptr) return best;
    const float local_x = world_x - static_cast<float>(static_cast<int>(world_x / kRoomW) * kRoomW);
    const float local_z = world_z - static_cast<float>(static_cast<int>(world_z / kRoomH) * kRoomH);
    if (const auto climb = layout->project_climb(local_x, local_z);
        climb && climb->y <= max_y && (!best || climb->y > *best)) {
        best = climb->y;
    }
    return best;
}

bool AuthoredWorldGeometry::blocked_xz(float x0, float z0, float x1, float z1, float y, float height,
                                       std::uint32_t mask) const {
    (void)x0;
    (void)z0;
    (void)x1;
    (void)z1;
    (void)y;
    (void)height;
    (void)mask;
    // The current authored slice has terrain supports and climbs, but no authored solid props yet.
    // Floor transitions remain authoritative; accepting an un-authored wall here would invent
    // collision from a visual guess.
    return false;
}

TerrainPoint AuthoredWorldGeometry::project(float world_x, float world_z) const {
    TerrainPoint result{.x = world_x, .y = 0.0f, .z = world_z, .climbing = false};
    const TerrainLayout* layout = layout_at(world_x, world_z);
    if (layout == nullptr) return result;
    const float local_x = world_x - static_cast<float>(static_cast<int>(world_x / kRoomW) * kRoomW);
    const float local_z = world_z - static_cast<float>(static_cast<int>(world_z / kRoomH) * kRoomH);
    if (const auto climb = layout->project_climb(local_x, local_z)) {
        result = *climb;
        result.x += static_cast<float>(static_cast<int>(world_x / kRoomW) * kRoomW);
        result.z += static_cast<float>(static_cast<int>(world_z / kRoomH) * kRoomH);
        return result;
    }
    for (const TerrainSupport& support : layout->supports()) {
        const bool inside =
            support.source_projected ? support.contains(local_x, local_z) : support.contains_world(local_x, local_z);
        if (!inside || support.level < result.y) continue;
        result.y = support.level;
        if (support.source_projected) result.z = world_z + support.level;
    }
    return result;
}

} // namespace ffa::world
