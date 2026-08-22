#include "world/terrain_support_geometry.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <numeric>
#include <utility>
#include <vector>

#include "world/room_scene_geometry.h"

namespace ffa::world {
namespace {

using Point    = TerrainFacadePoint;
using Triangle = std::array<Point, 3>;

float cross(const Point& a, const Point& b, const Point& c) {
    return (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x);
}

float signed_twice_area(std::span<const Point> polygon) {
    float area = 0.0f;
    for (std::size_t i = 0; i < polygon.size(); ++i) {
        const Point& a = polygon[i];
        const Point& b = polygon[(i + 1) % polygon.size()];
        area += a.x * b.z - b.x * a.z;
    }
    return area;
}

float triangle_area(const Triangle& triangle) { return std::abs(cross(triangle[0], triangle[1], triangle[2])) * 0.5f; }

bool point_in_clockwise_triangle(const Point& point, const Triangle& triangle) {
    return cross(triangle[0], triangle[1], point) <= kTerrainGeometryEpsilon &&
           cross(triangle[1], triangle[2], point) <= kTerrainGeometryEpsilon &&
           cross(triangle[2], triangle[0], point) <= kTerrainGeometryEpsilon;
}

std::vector<Triangle> triangulate(std::span<const Point> outline) {
    if (outline.size() < 3 || std::abs(signed_twice_area(outline)) <= kTerrainGeometryEpsilon) return {};

    std::vector<Point> polygon(outline.begin(), outline.end());
    if (signed_twice_area(polygon) > 0.0f) std::reverse(polygon.begin(), polygon.end());

    // Collinear vertices remain meaningful in TerrainSupport: a facade source column can own each
    // of those edges independently. Tessellation has no such ownership, so remove only its local
    // copy before ear clipping while the authoritative outline stays untouched.
    for (std::size_t i = 0; polygon.size() > 3 && i < polygon.size();) {
        const Point& previous = polygon[(i + polygon.size() - 1) % polygon.size()];
        const Point& current  = polygon[i];
        const Point& next     = polygon[(i + 1) % polygon.size()];
        if (std::abs(cross(previous, current, next)) <= kTerrainGeometryEpsilon) {
            polygon.erase(polygon.begin() + static_cast<std::ptrdiff_t>(i));
            if (i == polygon.size()) i = 0;
        } else {
            ++i;
        }
    }

    std::vector<std::size_t> remaining(polygon.size());
    for (std::size_t i = 0; i < remaining.size(); ++i) remaining[i] = i;

    std::vector<Triangle> triangles;
    triangles.reserve(polygon.size() - 2);
    while (remaining.size() > 3) {
        bool removed_ear = false;
        for (std::size_t i = 0; i < remaining.size(); ++i) {
            const std::size_t previous = remaining[(i + remaining.size() - 1) % remaining.size()];
            const std::size_t current  = remaining[i];
            const std::size_t next     = remaining[(i + 1) % remaining.size()];
            const Triangle ear         = {polygon[previous], polygon[current], polygon[next]};
            if (cross(ear[0], ear[1], ear[2]) >= -kTerrainGeometryEpsilon) continue;

            bool contains_vertex = false;
            for (const std::size_t candidate : remaining) {
                if (candidate == previous || candidate == current || candidate == next) continue;
                if (point_in_clockwise_triangle(polygon[candidate], ear)) {
                    contains_vertex = true;
                    break;
                }
            }
            if (contains_vertex) continue;

            triangles.push_back(ear);
            remaining.erase(remaining.begin() + static_cast<std::ptrdiff_t>(i));
            removed_ear = true;
            break;
        }
        // TerrainLayout validates simple polygons. If an outline nevertheless reaches this branch,
        // returning no geometry is safer than emitting a
        // partially triangulated cap whose area no longer agrees with its collision support.
        if (!removed_ear) return {};
    }
    triangles.push_back({polygon[remaining[0]], polygon[remaining[1]], polygon[remaining[2]]});
    return triangles;
}

enum class ClipAxis : std::uint8_t { kX, kZ };

float coordinate(const Point& point, ClipAxis axis) { return axis == ClipAxis::kX ? point.x : point.z; }

Point intersect_boundary(const Point& a, const Point& b, ClipAxis axis, float boundary) {
    const float from = coordinate(a, axis);
    const float to   = coordinate(b, axis);
    const float t    = (boundary - from) / (to - from);
    return {.x = std::lerp(a.x, b.x, t), .z = std::lerp(a.z, b.z, t)};
}

std::vector<Point> clip_half_plane(std::span<const Point> input, ClipAxis axis, float boundary, bool keep_greater) {
    std::vector<Point> output;
    if (input.empty()) return output;
    output.reserve(input.size() + 1);
    const auto inside = [&](const Point& point) {
        const float value = coordinate(point, axis);
        return keep_greater ? value >= boundary - kTerrainGeometryEpsilon : value <= boundary + kTerrainGeometryEpsilon;
    };

    Point previous       = input.back();
    bool previous_inside = inside(previous);
    for (const Point& current : input) {
        const bool current_inside = inside(current);
        if (previous_inside != current_inside) {
            output.push_back(intersect_boundary(previous, current, axis, boundary));
        }
        if (current_inside) output.push_back(current);
        previous        = current;
        previous_inside = current_inside;
    }
    return output;
}

bool same_point(const Point& a, const Point& b) {
    return std::abs(a.x - b.x) <= kTerrainGeometryEpsilon && std::abs(a.z - b.z) <= kTerrainGeometryEpsilon;
}

void remove_duplicate_vertices(std::vector<Point>& polygon) {
    if (polygon.empty()) return;
    std::vector<Point> unique;
    unique.reserve(polygon.size());
    for (const Point& point : polygon) {
        if (unique.empty() || !same_point(unique.back(), point)) unique.push_back(point);
    }
    if (unique.size() > 1 && same_point(unique.front(), unique.back())) unique.pop_back();
    polygon = std::move(unique);
}

std::vector<Point> clip_to_rectangle(const Triangle& triangle, float x0, float z0, float x1, float z1) {
    std::vector<Point> polygon(triangle.begin(), triangle.end());
    polygon = clip_half_plane(polygon, ClipAxis::kX, x0, true);
    polygon = clip_half_plane(polygon, ClipAxis::kX, x1, false);
    polygon = clip_half_plane(polygon, ClipAxis::kZ, z0, true);
    polygon = clip_half_plane(polygon, ClipAxis::kZ, z1, false);
    remove_duplicate_vertices(polygon);
    return polygon;
}

float sample_shade(const TerrainShadeGrid& grid, float local_x, float local_z) {
    const float fx  = std::clamp(local_x, 0.0f, 1.0f) * 2.0f;
    const float fz  = std::clamp(local_z, 0.0f, 1.0f) * 2.0f;
    const int ix    = std::min(static_cast<int>(fx), 1);
    const int iz    = std::min(static_cast<int>(fz), 1);
    const float tx  = fx - static_cast<float>(ix);
    const float tz  = fz - static_cast<float>(iz);
    const float a00 = grid[static_cast<std::size_t>(iz * 3 + ix)];
    const float a10 = grid[static_cast<std::size_t>(iz * 3 + ix + 1)];
    const float a01 = grid[static_cast<std::size_t>((iz + 1) * 3 + ix)];
    const float a11 = grid[static_cast<std::size_t>((iz + 1) * 3 + ix + 1)];
    return std::lerp(std::lerp(a00, a10, tx), std::lerp(a01, a11, tx), tz);
}

Vertex make_vertex(const Point& point, float level, int cell_x, int cell_z, int quadrant_x, int quadrant_z,
                   const CellArt::Sub& art, const TerrainShadeGrid& shading) {
    float u0 = static_cast<float>(art.tile % kBgAtlasCols) / static_cast<float>(kBgAtlasCols) + kBgHalfTexelU;
    float u1 = u0 + 1.0f / static_cast<float>(kBgAtlasCols) - 2.0f * kBgHalfTexelU;
    float v0 = static_cast<float>(art.tile / kBgAtlasCols) / static_cast<float>(kBgAtlasRows) + kBgHalfTexelV;
    float v1 = v0 + 1.0f / static_cast<float>(kBgAtlasRows) - 2.0f * kBgHalfTexelV;
    if (art.flip_x) std::swap(u0, u1);
    if (art.flip_y) std::swap(v0, v1);

    const float local_x    = point.x - static_cast<float>(cell_x);
    const float local_z    = point.z - static_cast<float>(cell_z);
    const float quadrant_u = std::clamp(local_x * 2.0f - static_cast<float>(quadrant_x), 0.0f, 1.0f);
    const float quadrant_v = std::clamp(local_z * 2.0f - static_cast<float>(quadrant_z), 0.0f, 1.0f);
    return {.x       = point.x,
            .y       = level,
            .z       = point.z,
            .nx      = 0.0f,
            .ny      = 1.0f,
            .nz      = 0.0f,
            .u       = std::lerp(u0, u1, quadrant_u),
            .v       = std::lerp(v0, v1, quadrant_v),
            .palette = static_cast<float>(art.palette),
            .shade   = sample_shade(shading, local_x, local_z)};
}

} // namespace

bool terrain_support_owns_cell(const TerrainSupport& support, int cell_x, int cell_z) {
    if (cell_x < 0 || cell_z < 0 || cell_x >= kRoomW || cell_z >= kRoomH) return false;
    const float x0 = static_cast<float>(cell_x);
    const float z0 = static_cast<float>(cell_z);
    const float x1 = x0 + 1.0f;
    const float z1 = z0 + 1.0f;
    for (const Triangle& triangle : triangulate(support.outline)) {
        std::vector<Point> clipped = clip_to_rectangle(triangle, x0, z0, x1, z1);
        if (clipped.size() >= 3 && std::abs(signed_twice_area(clipped)) * 0.5f > kTerrainGeometryEpsilon) return true;
    }
    return false;
}

void append_cell_ground(std::vector<Vertex>& vertices, int cell_x, int cell_z, float level, const CellArt& art,
                        const TerrainShadeGrid& shading) {
    for (int quadrant_z = 0; quadrant_z < 2; ++quadrant_z) {
        for (int quadrant_x = 0; quadrant_x < 2; ++quadrant_x) {
            const float x0                  = static_cast<float>(cell_x) + static_cast<float>(quadrant_x) * 0.5f;
            const float z0                  = static_cast<float>(cell_z) + static_cast<float>(quadrant_z) * 0.5f;
            const float x1                  = x0 + 0.5f;
            const float z1                  = z0 + 0.5f;
            const std::array<Point, 4> quad = {{{x0, z0}, {x0, z1}, {x1, z1}, {x1, z0}}};
            const CellArt::Sub& sub         = art.sub[quadrant_z * 2 + quadrant_x];
            for (const int index : {0, 1, 2, 0, 2, 3}) {
                vertices.push_back(make_vertex(quad[static_cast<std::size_t>(index)], level, cell_x, cell_z, quadrant_x,
                                               quadrant_z, sub, shading));
            }
        }
    }
}

TerrainSupportGeometryStats append_terrain_support_cap(std::vector<Vertex>& vertices, const TerrainSupport& support,
                                                       std::span<const CellArt> room_art,
                                                       std::span<const TerrainShadeGrid> room_shading) {
    TerrainSupportGeometryStats stats;
    stats.complete_room_art = room_art.size() >= static_cast<std::size_t>(kRoomW * kRoomH);
    stats.complete_shading  = room_shading.size() >= static_cast<std::size_t>(kRoomW * kRoomH);
    if (!stats.complete_room_art || !stats.complete_shading || !std::isfinite(support.level)) return stats;

    const std::vector<Triangle> support_triangles = triangulate(support.outline);
    stats.source_triangles                        = static_cast<int>(support_triangles.size());
    if (support_triangles.empty()) return stats;

    const std::size_t first_vertex = vertices.size();
    for (int cell_z = 0; cell_z < kRoomH; ++cell_z) {
        for (int cell_x = 0; cell_x < kRoomW; ++cell_x) {
            const std::size_t cell = static_cast<std::size_t>(cell_z * kRoomW + cell_x);
            for (int quadrant_z = 0; quadrant_z < 2; ++quadrant_z) {
                for (int quadrant_x = 0; quadrant_x < 2; ++quadrant_x) {
                    const float x0        = static_cast<float>(cell_x) + static_cast<float>(quadrant_x) * 0.5f;
                    const float z0        = static_cast<float>(cell_z) + static_cast<float>(quadrant_z) * 0.5f;
                    const float x1        = x0 + 0.5f;
                    const float z1        = z0 + 0.5f;
                    bool quadrant_emitted = false;
                    for (const Triangle& source : support_triangles) {
                        std::vector<Point> clipped = clip_to_rectangle(source, x0, z0, x1, z1);
                        if (clipped.size() < 3) continue;
                        if (signed_twice_area(clipped) > 0.0f) std::reverse(clipped.begin(), clipped.end());

                        const int quadrant = quadrant_z * 2 + quadrant_x;
                        for (std::size_t i = 1; i + 1 < clipped.size(); ++i) {
                            const Triangle emitted = {clipped[0], clipped[i], clipped[i + 1]};
                            const float area       = triangle_area(emitted);
                            if (area <= kTerrainGeometryEpsilon) continue;
                            for (const Point& point : emitted) {
                                vertices.push_back(make_vertex(point, support.level, cell_x, cell_z, quadrant_x,
                                                               quadrant_z, room_art[cell].sub[quadrant],
                                                               room_shading[cell]));
                            }
                            stats.projected_area += area;
                            ++stats.triangles;
                            quadrant_emitted = true;
                        }
                    }
                    if (quadrant_emitted) ++stats.clipped_quadrants;
                }
            }
        }
    }
    stats.vertices = static_cast<int>(vertices.size() - first_vertex);
    return stats;
}

TerrainSupportSkirtStats append_terrain_support_skirts(std::vector<Vertex>& vertices, const TerrainLayout& layout,
                                                       std::span<const std::uint8_t> room_tiles,
                                                       std::span<const CellArt> room_art, float shade) {
    TerrainSupportSkirtStats stats;
    if (room_tiles.size() < static_cast<std::size_t>(kRoomW * kRoomH) ||
        room_art.size() < static_cast<std::size_t>(kRoomW * kRoomH)) {
        stats.missing_wall_art = static_cast<int>(layout.supports().size());
        return stats;
    }
    const std::size_t first_vertex = vertices.size();
    for (const TerrainSupport& support : layout.supports()) {
        const auto art_cell = std::ranges::find(room_tiles, static_cast<std::uint8_t>(support.wall_metatile));
        if (art_cell == room_tiles.end()) {
            ++stats.missing_wall_art;
            continue;
        }
        const CellArt wall_art = room_art[static_cast<std::size_t>(art_cell - room_tiles.begin())];
        const int edge_count   = static_cast<int>(support.outline.size());
        for (int edge = 0; edge < edge_count; ++edge) {
            if (support.edge_is_open(edge)) continue;
            const Point& start = support.outline[static_cast<std::size_t>(edge)];
            const Point& end   = support.outline[static_cast<std::size_t>((edge + 1) % edge_count)];
            const Point midpoint{.x = std::midpoint(start.x, end.x), .z = std::midpoint(start.z, end.z)};

            float adjacent_level  = 0.0f;
            bool hidden_by_higher = false;
            for (const TerrainSupport& other : layout.supports()) {
                if (&other == &support || !other.contains(midpoint.x, midpoint.z)) continue;
                if (other.level >= support.level) {
                    hidden_by_higher = true;
                    break;
                }
                adjacent_level = std::max(adjacent_level, other.level);
            }
            if (hidden_by_higher) continue;

            const TerrainFacade* facade_owner = nullptr;
            for (const TerrainFacade& facade : layout.facades()) {
                if (facade.support_name != support.name) continue;
                for (std::size_t span = 1; span < facade.support_vertices.size(); ++span) {
                    int covered = facade.support_vertices[span - 1];
                    while (covered != facade.support_vertices[span]) {
                        if (covered == edge) facade_owner = &facade;
                        covered = (covered + 1) % edge_count;
                    }
                }
            }
            float skirt_top = support.level;
            if (facade_owner != nullptr) {
                if (facade_owner->bottom < adjacent_level - kTerrainGeometryEpsilon) { ++stats.overlapping_facade; }
                skirt_top = facade_owner->bottom;
            }
            if (skirt_top <= adjacent_level + kTerrainGeometryEpsilon) continue;

            const float height = skirt_top - adjacent_level;
            const int rows     = std::max(1, static_cast<int>(std::ceil(height)));
            std::vector<CellArt> repeated_art(static_cast<std::size_t>(rows), wall_art);
            const float base[3]   = {start.x, adjacent_level, start.z};
            const float right[3]  = {end.x - start.x, 0.0f, end.z - start.z};
            const float up[3]     = {0.0f, height, 0.0f};
            const float length    = std::hypot(right[0], right[2]);
            const float normal[3] = {-right[2] / length, 0.0f, right[0] / length};
            push_standing_art(vertices, base, right, up, normal, repeated_art.data(), 1, rows, shade);
            ++stats.edges;
        }
    }
    stats.vertices = static_cast<int>(vertices.size() - first_vertex);
    return stats;
}

} // namespace ffa::world
