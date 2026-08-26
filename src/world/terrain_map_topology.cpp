#include "world/terrain_map_topology.h"

#include <algorithm>
#include <cmath>
#include <numeric>
#include <optional>
#include <utility>

#include "world/terrain_polygon.h"

namespace ffa::world {
namespace {

std::optional<TerrainSupport> clip_support_to_room(const TerrainSupport& source, int room_x, int room_y) {
    const float origin_x = static_cast<float>(room_x * kRoomW);
    const float origin_z = static_cast<float>(room_y * kRoomH);
    std::vector<TerrainFacadePoint> clipped =
        clip_terrain_polygon_to_rectangle(source.outline, origin_x, origin_z, origin_x + kRoomW, origin_z + kRoomH);
    if (clipped.size() < 3 || std::abs(terrain_polygon_signed_twice_area(clipped)) <= kTerrainGeometryEpsilon) {
        return std::nullopt;
    }

    TerrainSupport local = source;
    local.outline        = std::move(clipped);
    local.open_edges.clear();
    for (TerrainFacadePoint& point : local.outline) {
        point.x -= origin_x;
        point.z -= origin_z;
    }

    constexpr float kAcrossBoundary = 0.01f;
    for (std::size_t edge = 0; edge < local.outline.size(); ++edge) {
        const TerrainFacadePoint& a = local.outline[edge];
        const TerrainFacadePoint& b = local.outline[(edge + 1) % local.outline.size()];
        float sample_x              = origin_x + std::midpoint(a.x, b.x);
        float sample_z              = origin_z + std::midpoint(a.z, b.z);
        bool on_boundary            = false;
        if (a.x == 0.0f && b.x == 0.0f) {
            sample_x -= kAcrossBoundary;
            on_boundary = true;
        } else if (a.x == static_cast<float>(kRoomW) && b.x == static_cast<float>(kRoomW)) {
            sample_x += kAcrossBoundary;
            on_boundary = true;
        } else if (a.z == 0.0f && b.z == 0.0f) {
            sample_z -= kAcrossBoundary;
            on_boundary = true;
        } else if (a.z == static_cast<float>(kRoomH) && b.z == static_cast<float>(kRoomH)) {
            sample_z += kAcrossBoundary;
            on_boundary = true;
        }
        if (on_boundary && source.contains(sample_x, sample_z)) local.open_edges.push_back(static_cast<int>(edge));
    }
    return local;
}

bool same_coordinate(float a, float b) { return std::abs(a - b) <= kTerrainGeometryEpsilon; }

} // namespace

bool TerrainMapTopology::add_views(std::map<std::array<int, 3>, TerrainLayout>& layouts, int map,
                                   std::span<const TerrainSupport> supports, std::span<const TerrainClimb> climbs,
                                   const std::filesystem::path& path, std::string& error) {
    for (const TerrainSupport& support : supports) {
        const auto [min_x, max_x] = std::ranges::minmax_element(support.outline, {}, &TerrainFacadePoint::x);
        const auto [min_z, max_z] = std::ranges::minmax_element(support.outline, {}, &TerrainFacadePoint::z);
        const int first_room_x    = static_cast<int>(std::floor(min_x->x / kRoomW));
        const int last_room_x     = static_cast<int>(std::ceil(max_x->x / kRoomW)) - 1;
        const int first_room_y    = static_cast<int>(std::floor(min_z->z / kRoomH));
        const int last_room_y     = static_cast<int>(std::ceil(max_z->z / kRoomH)) - 1;
        for (int room_y = first_room_y; room_y <= last_room_y; ++room_y) {
            for (int room_x = first_room_x; room_x <= last_room_x; ++room_x) {
                std::optional<TerrainSupport> local = clip_support_to_room(support, room_x, room_y);
                if (!local) continue;
                const std::array key  = {map, room_x, room_y};
                TerrainLayout& layout = layouts[key];
                layout.map            = map;
                layout.room_x         = room_x;
                layout.room_y         = room_y;
                layout.path           = path;
                if (layout.support(local->name) != nullptr) {
                    error = path.string() + ": duplicate clipped support '" + local->name + "' in room (" +
                            std::to_string(room_x) + "," + std::to_string(room_y) + ")";
                    return false;
                }
                layout.add_support(std::move(*local));
            }
        }
    }

    // Map-space climbs are map-global cell segments; every room view they touch receives the
    // climb translated into its own room-local guest coordinates. Unlike supports, a climb is not
    // clipped: the full segment stays in each touched room so projection keeps working across the
    // boundary, and a room overlay for the same vine remains the nearer, more exact authority.
    for (const TerrainClimb& climb : climbs) {
        const float min_x      = std::min(climb.guest_x0, climb.guest_x1) - climb.half_width;
        const float max_x      = std::max(climb.guest_x0, climb.guest_x1) + climb.half_width;
        const float min_z      = std::min(climb.guest_z0, climb.guest_z1) - climb.half_width;
        const float max_z      = std::max(climb.guest_z0, climb.guest_z1) + climb.half_width;
        const int first_room_x = static_cast<int>(std::floor(min_x / kRoomW));
        const int last_room_x  = static_cast<int>(std::floor(max_x / kRoomW));
        const int first_room_y = static_cast<int>(std::floor(min_z / kRoomH));
        const int last_room_y  = static_cast<int>(std::floor(max_z / kRoomH));
        for (int room_y = first_room_y; room_y <= last_room_y; ++room_y) {
            for (int room_x = first_room_x; room_x <= last_room_x; ++room_x) {
                if (room_x < 0 || room_y < 0) continue;
                const std::array key  = {map, room_x, room_y};
                TerrainLayout& layout = layouts[key];
                layout.map            = map;
                layout.room_x         = room_x;
                layout.room_y         = room_y;
                layout.path           = path;
                const float origin_x  = static_cast<float>(room_x * kRoomW);
                const float origin_z  = static_cast<float>(room_y * kRoomH);
                TerrainClimb local    = climb;
                local.guest_x0 -= origin_x;
                local.guest_z0 -= origin_z;
                local.guest_x1 -= origin_x;
                local.guest_z1 -= origin_z;
                local.world_x0 -= origin_x;
                local.world_z0 -= origin_z;
                local.world_x1 -= origin_x;
                local.world_z1 -= origin_z;
                layout.add_climb(local);
            }
        }
    }
    return true;
}

bool TerrainMapTopology::validate_seams(const std::map<std::array<int, 3>, TerrainLayout>& layouts,
                                        std::string& error) {
    for (const auto& [key, layout] : layouts) {
        for (const TerrainSupport& support : layout.supports()) {
            for (const int edge : support.open_edges) {
                const TerrainFacadePoint& start = support.outline[static_cast<std::size_t>(edge)];
                const TerrainFacadePoint& end =
                    support.outline[(static_cast<std::size_t>(edge) + 1) % support.outline.size()];
                int dx = 0;
                int dz = 0;
                if (same_coordinate(start.x, 0.0f) && same_coordinate(end.x, 0.0f)) {
                    dx = -1;
                } else if (same_coordinate(start.x, static_cast<float>(kRoomW)) &&
                           same_coordinate(end.x, static_cast<float>(kRoomW))) {
                    dx = 1;
                } else if (same_coordinate(start.z, 0.0f) && same_coordinate(end.z, 0.0f)) {
                    dz = -1;
                } else if (same_coordinate(start.z, static_cast<float>(kRoomH)) &&
                           same_coordinate(end.z, static_cast<float>(kRoomH))) {
                    dz = 1;
                } else {
                    error = layout.path.string() + ": clipped support '" + support.name +
                            "' has an open edge away from a room boundary";
                    return false;
                }

                const auto neighbor = layouts.find({key[0], key[1] + dx, key[2] + dz});
                const TerrainSupport* continuation =
                    neighbor == layouts.end() ? nullptr : neighbor->second.support(support.name);
                if (continuation == nullptr || continuation->level != support.level ||
                    continuation->wall_metatile != support.wall_metatile ||
                    continuation->source_projected != support.source_projected) {
                    error = layout.path.string() + ": clipped support '" + support.name +
                            "' has no matching continuation in room (" + std::to_string(key[1] + dx) + "," +
                            std::to_string(key[2] + dz) + ")";
                    return false;
                }

                const float offset_x = static_cast<float>(dx * kRoomW);
                const float offset_z = static_cast<float>(dz * kRoomH);
                bool matched         = false;
                for (std::size_t other_edge = 0; other_edge < continuation->outline.size(); ++other_edge) {
                    const TerrainFacadePoint& other_start = continuation->outline[other_edge];
                    const TerrainFacadePoint& other_end =
                        continuation->outline[(other_edge + 1) % continuation->outline.size()];
                    if (same_coordinate(start.x, other_end.x + offset_x) &&
                        same_coordinate(start.z, other_end.z + offset_z) &&
                        same_coordinate(end.x, other_start.x + offset_x) &&
                        same_coordinate(end.z, other_start.z + offset_z) &&
                        continuation->edge_is_open(static_cast<int>(other_edge))) {
                        matched = true;
                        break;
                    }
                }
                if (!matched) {
                    error = layout.path.string() + ": clipped support '" + support.name +
                            "' has a room seam whose endpoints do not match its neighbor";
                    return false;
                }
            }
        }
    }
    return true;
}

} // namespace ffa::world
