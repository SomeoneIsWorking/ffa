#include "world/terrain_layout.h"

#include <algorithm>
#include <utility>

namespace ffa::world {

std::optional<float> TerrainLayout::cell_level(int x, int y) const {
    if (x < 0 || y < 0 || x >= kRoomW || y >= kRoomH) return std::nullopt;
    return levels_[static_cast<std::size_t>(y * kRoomW + x)];
}

void TerrainLayout::set_cell_level(int x, int y, float level) {
    levels_[static_cast<std::size_t>(y * kRoomW + x)] = level;
}

void TerrainLayout::clear_cell_level(int x, int y) { levels_[static_cast<std::size_t>(y * kRoomW + x)].reset(); }

void TerrainLayout::add_facade(TerrainFacade facade) { facades_.push_back(std::move(facade)); }

void TerrainLayout::add_climb(TerrainClimb climb) { climbs_.push_back(climb); }

void TerrainLayout::add_support(TerrainSupport support) { supports_.push_back(std::move(support)); }

void TerrainLayout::set_backdrop(TerrainBackdrop backdrop) { backdrop_ = backdrop; }

bool TerrainLayout::set_support_closure(std::string_view name, bool close_unfacaded_edges) {
    auto it = std::ranges::find_if(supports_, [&](const TerrainSupport& support) { return support.name == name; });
    if (it == supports_.end()) return false;
    it->close_unfacaded_edges = close_unfacaded_edges;
    return true;
}

const TerrainFacade* TerrainLayout::facade_at_source_cell(int x, int y) const {
    const auto it =
        std::ranges::find_if(facades_, [&](const TerrainFacade& facade) { return facade.owns_source_cell(x, y); });
    return it == facades_.end() ? nullptr : &*it;
}

const TerrainSupport* TerrainLayout::support(std::string_view name) const {
    const auto it =
        std::ranges::find_if(supports_, [&](const TerrainSupport& candidate) { return candidate.name == name; });
    return it == supports_.end() ? nullptr : &*it;
}

std::optional<float> TerrainLayout::support_height_at(float x, float z) const {
    std::optional<float> height;
    for (const TerrainSupport& candidate : supports_) {
        if (!candidate.contains(x, z)) continue;
        height = height ? std::max(*height, candidate.level) : candidate.level;
    }
    return height;
}

std::optional<TerrainPoint> TerrainLayout::project_support(float guest_x, float guest_z) const {
    const TerrainSupport* highest = nullptr;
    for (const TerrainSupport& candidate : supports_) {
        if (!candidate.contains(guest_x, guest_z) || (highest != nullptr && candidate.level <= highest->level)) {
            continue;
        }
        highest = &candidate;
    }
    if (highest == nullptr) return std::nullopt;
    const TerrainFacadePoint world = highest->world_point({guest_x, guest_z});
    return TerrainPoint{.x = world.x, .y = highest->level, .z = world.z, .climbing = false};
}

std::optional<TerrainPoint> TerrainLayout::project_climb(float guest_x, float guest_z) const {
    const TerrainClimb* best = nullptr;
    float best_distance2     = 0.0f;
    float best_t             = 0.0f;
    for (const TerrainClimb& climb : climbs_) {
        const float dx      = climb.guest_x1 - climb.guest_x0;
        const float dz      = climb.guest_z1 - climb.guest_z0;
        const float length2 = dx * dx + dz * dz;
        const float t       = ((guest_x - climb.guest_x0) * dx + (guest_z - climb.guest_z0) * dz) / length2;
        if (t < 0.0f || t > 1.0f) continue;
        const float nearest_x = climb.guest_x0 + dx * t;
        const float nearest_z = climb.guest_z0 + dz * t;
        const float offset_x  = guest_x - nearest_x;
        const float offset_z  = guest_z - nearest_z;
        const float distance2 = offset_x * offset_x + offset_z * offset_z;
        if (distance2 > climb.half_width * climb.half_width || (best != nullptr && distance2 >= best_distance2)) {
            continue;
        }
        best           = &climb;
        best_distance2 = distance2;
        best_t         = t;
    }
    if (best == nullptr) return std::nullopt;
    return TerrainPoint{
        .x        = best->world_x0 + (best->world_x1 - best->world_x0) * best_t,
        .y        = best->bottom + (best->top - best->bottom) * best_t,
        .z        = best->world_z0 + (best->world_z1 - best->world_z0) * best_t,
        .climbing = true,
    };
}

} // namespace ffa::world
