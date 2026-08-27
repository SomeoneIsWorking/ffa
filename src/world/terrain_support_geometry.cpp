#include "world/terrain_support_geometry.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <numeric>
#include <optional>
#include <utility>
#include <vector>

#include "world/room_patterns.h"
#include "world/terrain_polygon.h"
#include "world/terrain_wall_geometry.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {
namespace {

static_assert(kVoxelsPerCell % kTerrainVoxelsPerCell == 0);
static_assert(kTerrainVoxelsPerCell % 2 == 0);

using Point    = TerrainFacadePoint;
using Triangle = std::array<Point, 3>;

float cross(const Point& a, const Point& b, const Point& c) {
    return (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x);
}

float triangle_area(const Triangle& triangle) { return std::abs(cross(triangle[0], triangle[1], triangle[2])) * 0.5f; }

bool point_in_clockwise_triangle(const Point& point, const Triangle& triangle) {
    return cross(triangle[0], triangle[1], point) <= kTerrainGeometryEpsilon &&
           cross(triangle[1], triangle[2], point) <= kTerrainGeometryEpsilon &&
           cross(triangle[2], triangle[0], point) <= kTerrainGeometryEpsilon;
}

std::vector<Triangle> triangulate(std::span<const Point> outline) {
    if (outline.size() < 3 || std::abs(terrain_polygon_signed_twice_area(outline)) <= kTerrainGeometryEpsilon)
        return {};

    std::vector<Point> polygon(outline.begin(), outline.end());
    if (terrain_polygon_signed_twice_area(polygon) > 0.0f) std::reverse(polygon.begin(), polygon.end());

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

Vertex make_vertex(const Point& point, float level, const std::array<float, 3>& normal, int cell_x, int cell_z,
                   int quadrant_x, int quadrant_z, const CellArt::Sub& art, const TerrainShadeGrid& shading,
                   const Point* source_point = nullptr) {
    float u0 = static_cast<float>(art.tile % kBgAtlasCols) / static_cast<float>(kBgAtlasCols) + kBgHalfTexelU;
    float u1 = u0 + 1.0f / static_cast<float>(kBgAtlasCols) - 2.0f * kBgHalfTexelU;
    float v0 = static_cast<float>(art.tile / kBgAtlasCols) / static_cast<float>(kBgAtlasRows) + kBgHalfTexelV;
    float v1 = v0 + 1.0f / static_cast<float>(kBgAtlasRows) - 2.0f * kBgHalfTexelV;
    if (art.flip_x) std::swap(u0, u1);
    if (art.flip_y) std::swap(v0, v1);

    const Point& texture_point = source_point != nullptr ? *source_point : point;
    const float local_x        = texture_point.x - static_cast<float>(cell_x);
    const float local_z        = texture_point.z - static_cast<float>(cell_z);
    const float quadrant_u     = std::clamp(local_x * 2.0f - static_cast<float>(quadrant_x), 0.0f, 1.0f);
    const float quadrant_v     = std::clamp(local_z * 2.0f - static_cast<float>(quadrant_z), 0.0f, 1.0f);
    return {.x       = point.x,
            .y       = level,
            .z       = point.z,
            .nx      = normal[0],
            .ny      = normal[1],
            .nz      = normal[2],
            .u       = std::lerp(u0, u1, quadrant_u),
            .v       = std::lerp(v0, v1, quadrant_v),
            .palette = static_cast<float>(art.palette),
            .shade   = sample_shade(shading, local_x, local_z)};
}

void push_voxel_top(std::vector<Vertex>& vertices, int pixel_x, int pixel_z, float level, float world_z_offset,
                    const CellArt& art, int art_x, int art_z, int art_size, float shade) {
    constexpr float kScale     = 1.0f / static_cast<float>(kTerrainVoxelsPerCell);
    const float x0             = static_cast<float>(pixel_x) * kScale;
    const float z0             = static_cast<float>(pixel_z) * kScale + world_z_offset;
    const float x1             = x0 + kScale;
    const float z1             = z0 + kScale;
    const float points[4][3]   = {{x0, level, z0}, {x0, level, z1}, {x1, level, z1}, {x1, level, z0}};
    constexpr float kNormal[3] = {0.0f, 1.0f, 0.0f};
    append_textured_art_patch(vertices, points, kNormal, std::span(&art, 1), 1, 1, art_x, art_z, art_x + art_size,
                              art_z + art_size, shade);
}

bool is_cliff_art(TerrainClass terrain_class, bool include_shadow) {
    return terrain_class == TerrainClass::kCliffWall || terrain_class == TerrainClass::kCliffCornerW ||
           terrain_class == TerrainClass::kCliffCornerE || terrain_class == TerrainClass::kVine ||
           (include_shadow && terrain_class == TerrainClass::kCliffShadow);
}

std::array<float, 3> quad_normal(const float points[4][3]) {
    const std::array<float, 3> ab = {points[1][0] - points[0][0], points[1][1] - points[0][1],
                                     points[1][2] - points[0][2]};
    const std::array<float, 3> ac = {points[2][0] - points[0][0], points[2][1] - points[0][1],
                                     points[2][2] - points[0][2]};
    std::array<float, 3> normal   = {
        ab[1] * ac[2] - ab[2] * ac[1],
        ab[2] * ac[0] - ab[0] * ac[2],
        ab[0] * ac[1] - ab[1] * ac[0],
    };
    const float length = std::sqrt(normal[0] * normal[0] + normal[1] * normal[1] + normal[2] * normal[2]);
    if (length > 0.0f) {
        for (float& value : normal) value /= length;
    }
    return normal;
}

void append_projected_seams(std::vector<Vertex>& vertices, int cell_x, int cell_z, const CliffSurfaceCell& surface,
                            const CellArt& art) {
    constexpr float kShade = 0.90f;
    if (surface.close_east) {
        const float x            = static_cast<float>(cell_x + 1);
        const float north        = static_cast<float>(cell_z);
        const float south        = north + 1.0f;
        const float points[4][3] = {
            {x, surface.heights[1], north + surface.heights[1]},
            {x, surface.heights[3], south + surface.heights[3]},
            {x, surface.east_neighbor_heights[1], south + surface.east_neighbor_heights[1]},
            {x, surface.east_neighbor_heights[0], north + surface.east_neighbor_heights[0]},
        };
        const std::array<float, 3> normal = quad_normal(points);
        append_textured_art_patch(vertices, points, normal.data(), std::span(&art, 1), 1, 1, 0, 0, 16, 16, kShade);
    }
    if (surface.close_south) {
        const float west         = static_cast<float>(cell_x);
        const float east         = west + 1.0f;
        const float source       = static_cast<float>(cell_z + 1);
        const float points[4][3] = {
            {west, surface.heights[2], source + surface.heights[2]},
            {west, surface.south_neighbor_heights[0], source + surface.south_neighbor_heights[0]},
            {east, surface.south_neighbor_heights[1], source + surface.south_neighbor_heights[1]},
            {east, surface.heights[3], source + surface.heights[3]},
        };
        const std::array<float, 3> normal = quad_normal(points);
        append_textured_art_patch(vertices, points, normal.data(), std::span(&art, 1), 1, 1, 0, 0, 16, 16, kShade);
    }
}

std::optional<std::size_t> local_cliff_art_cell(const TerrainLayout& layout, const TerrainSupport& support,
                                                std::span<const std::uint8_t> room_tiles) {
    const auto exact = std::ranges::find(room_tiles, static_cast<std::uint8_t>(support.wall_metatile));
    if (exact != room_tiles.end()) return static_cast<std::size_t>(exact - room_tiles.begin());

    const float centre_x = std::accumulate(support.outline.begin(), support.outline.end(), 0.0f,
                                           [](float sum, const Point& point) { return sum + point.x; }) /
                           static_cast<float>(support.outline.size());
    const float centre_z = std::accumulate(support.outline.begin(), support.outline.end(), 0.0f,
                                           [](float sum, const Point& point) { return sum + point.z; }) /
                           static_cast<float>(support.outline.size());
    for (const bool include_shadow : {false, true}) {
        std::optional<std::size_t> best;
        float best_distance2 = 0.0f;
        for (std::size_t index = 0; index < room_tiles.size(); ++index) {
            if (!is_cliff_art(classify_metatile(layout.map, room_tiles[index]), include_shadow) &&
                room_tiles[index] != 0x0b) {
                continue;
            }
            const float dx        = static_cast<float>(index % kRoomW) + 0.5f - centre_x;
            const float dz        = static_cast<float>(index / kRoomW) + 0.5f - centre_z;
            const float distance2 = dx * dx + dz * dz;
            if (!best || distance2 < best_distance2) {
                best           = index;
                best_distance2 = distance2;
            }
        }
        if (best) return best;
    }
    return std::nullopt;
}

} // namespace

bool terrain_support_owns_cell(const TerrainSupport& support, int cell_x, int cell_z) {
    if (cell_x < 0 || cell_z < 0 || cell_x >= kRoomW || cell_z >= kRoomH) return false;
    const float x0 = static_cast<float>(cell_x);
    const float z0 = static_cast<float>(cell_z);
    const float x1 = x0 + 1.0f;
    const float z1 = z0 + 1.0f;
    for (const Triangle& triangle : triangulate(support.outline)) {
        std::vector<Point> clipped = clip_terrain_polygon_to_rectangle(triangle, x0, z0, x1, z1);
        if (clipped.size() >= 3 &&
            std::abs(terrain_polygon_signed_twice_area(clipped)) * 0.5f > kTerrainGeometryEpsilon) {
            return true;
        }
    }
    return false;
}

void append_cell_ground(std::vector<Vertex>& vertices, int cell_x, int cell_z, float level, const CellArt& art,
                        const TerrainShadeGrid& shading) {
    constexpr std::array<float, 3> kUp = {0.0f, 1.0f, 0.0f};
    for (int quadrant_z = 0; quadrant_z < 2; ++quadrant_z) {
        for (int quadrant_x = 0; quadrant_x < 2; ++quadrant_x) {
            const float x0                  = static_cast<float>(cell_x) + static_cast<float>(quadrant_x) * 0.5f;
            const float z0                  = static_cast<float>(cell_z) + static_cast<float>(quadrant_z) * 0.5f;
            const float x1                  = x0 + 0.5f;
            const float z1                  = z0 + 0.5f;
            const std::array<Point, 4> quad = {{{x0, z0}, {x0, z1}, {x1, z1}, {x1, z0}}};
            const CellArt::Sub& sub         = art.sub[quadrant_z * 2 + quadrant_x];
            for (const int index : {0, 1, 2, 0, 2, 3}) {
                vertices.push_back(make_vertex(quad[static_cast<std::size_t>(index)], level, kUp, cell_x, cell_z,
                                               quadrant_x, quadrant_z, sub, shading));
            }
        }
    }
}

void append_cell_surface(std::vector<Vertex>& vertices, int cell_x, int cell_z, const CliffSurfaceCell& surface,
                         const CellArt& art, const TerrainShadeGrid& shading) {
    for (int quadrant_z = 0; quadrant_z < 2; ++quadrant_z) {
        for (int quadrant_x = 0; quadrant_x < 2; ++quadrant_x) {
            const float local_x0                     = static_cast<float>(quadrant_x) * 0.5f;
            const float local_z0                     = static_cast<float>(quadrant_z) * 0.5f;
            const float local_x1                     = local_x0 + 0.5f;
            const float local_z1                     = local_z0 + 0.5f;
            const std::array<Point, 4> source_points = {
                {{static_cast<float>(cell_x) + local_x0, static_cast<float>(cell_z) + local_z0},
                 {static_cast<float>(cell_x) + local_x0, static_cast<float>(cell_z) + local_z1},
                 {static_cast<float>(cell_x) + local_x1, static_cast<float>(cell_z) + local_z1},
                 {static_cast<float>(cell_x) + local_x1, static_cast<float>(cell_z) + local_z0}}};
            const std::array<float, 4> levels = {
                cliff_surface_height_at(surface, local_x0, local_z0),
                cliff_surface_height_at(surface, local_x0, local_z1),
                cliff_surface_height_at(surface, local_x1, local_z1),
                cliff_surface_height_at(surface, local_x1, local_z0),
            };
            std::array<Point, 4> points = source_points;
            for (std::size_t point = 0; point < points.size(); ++point) {
                points[point].z = cliff_surface_world_z_at(surface, source_points[point].z,
                                                           source_points[point].x - static_cast<float>(cell_x),
                                                           source_points[point].z - static_cast<float>(cell_z));
            }
            const CellArt::Sub& sub = art.sub[static_cast<std::size_t>(quadrant_z * 2 + quadrant_x)];
            for (const std::array<int, 3> triangle : {std::array{0, 1, 2}, std::array{0, 2, 3}}) {
                const int a                 = triangle[0];
                const int b                 = triangle[1];
                const int c                 = triangle[2];
                const float ab_x            = points[b].x - points[a].x;
                const float ab_y            = levels[b] - levels[a];
                const float ab_z            = points[b].z - points[a].z;
                const float ac_x            = points[c].x - points[a].x;
                const float ac_y            = levels[c] - levels[a];
                const float ac_z            = points[c].z - points[a].z;
                std::array<float, 3> normal = {
                    ab_y * ac_z - ab_z * ac_y,
                    ab_z * ac_x - ab_x * ac_z,
                    ab_x * ac_y - ab_y * ac_x,
                };
                const float length = std::sqrt(normal[0] * normal[0] + normal[1] * normal[1] + normal[2] * normal[2]);
                if (length > 0.0f) {
                    for (float& value : normal) value /= length;
                }
                for (const int index : triangle) {
                    vertices.push_back(make_vertex(points[static_cast<std::size_t>(index)],
                                                   levels[static_cast<std::size_t>(index)], normal, cell_x, cell_z,
                                                   quadrant_x, quadrant_z, sub, shading,
                                                   &source_points[static_cast<std::size_t>(index)]));
                }
            }
        }
    }
    if (surface.source_projected) append_projected_seams(vertices, cell_x, cell_z, surface, art);
}

void append_profiled_cell_ground(std::vector<Vertex>& vertices, int cell_x, int cell_z, float fallback_level,
                                 const std::optional<CliffSurfaceCell>& surface, const CellArt& art,
                                 const TerrainShadeGrid& shading) {
    if (surface) {
        append_cell_surface(vertices, cell_x, cell_z, *surface, art, shading);
    } else {
        append_cell_ground(vertices, cell_x, cell_z, fallback_level, art, shading);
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

    struct Pixel {
        int x;
        int z;
        float coverage;
    };
    std::vector<Pixel> pixels;
    constexpr float kPixel = 1.0f / static_cast<float>(kTerrainVoxelsPerCell);
    for (int pixel_z = 0; pixel_z < kRoomH * kTerrainVoxelsPerCell; ++pixel_z) {
        for (int pixel_x = 0; pixel_x < kRoomW * kTerrainVoxelsPerCell; ++pixel_x) {
            const float x0 = static_cast<float>(pixel_x) * kPixel;
            const float z0 = static_cast<float>(pixel_z) * kPixel;
            float coverage = 0.0f;
            for (const Triangle& source : support_triangles) {
                const std::vector<Point> clipped =
                    clip_terrain_polygon_to_rectangle(source, x0, z0, x0 + kPixel, z0 + kPixel);
                if (clipped.size() < 3) continue;
                for (std::size_t i = 1; i + 1 < clipped.size(); ++i) {
                    coverage += triangle_area({clipped[0], clipped[i], clipped[i + 1]});
                }
            }
            if (coverage > kTerrainGeometryEpsilon) pixels.push_back({pixel_x, pixel_z, coverage});
        }
    }
    std::ranges::sort(pixels, [](const Pixel& lhs, const Pixel& rhs) {
        if (std::abs(lhs.coverage - rhs.coverage) > kTerrainGeometryEpsilon) return lhs.coverage > rhs.coverage;
        if ((lhs.x & 1) != (rhs.x & 1)) return (lhs.x & 1) == 0;
        if (lhs.z != rhs.z) return lhs.z < rhs.z;
        return lhs.x < rhs.x;
    });
    const int target_pixels =
        static_cast<int>(std::lround(support.area() * kTerrainVoxelsPerCell * kTerrainVoxelsPerCell));
    if (target_pixels < 0 || static_cast<std::size_t>(target_pixels) > pixels.size()) return stats;

    const std::size_t first_vertex = vertices.size();
    std::array<bool, kRoomW * kRoomH * 4> quadrant_emitted{};
    for (const Pixel& pixel : std::span(pixels).first(static_cast<std::size_t>(target_pixels))) {
        const int cell_x                        = pixel.x / kTerrainVoxelsPerCell;
        const int cell_z                        = pixel.z / kTerrainVoxelsPerCell;
        const int local_x                       = pixel.x % kTerrainVoxelsPerCell;
        const int local_z                       = pixel.z % kTerrainVoxelsPerCell;
        constexpr int kArtPixelsPerTerrainVoxel = kVoxelsPerCell / kTerrainVoxelsPerCell;
        const int art_x                         = local_x * kArtPixelsPerTerrainVoxel;
        const int art_z                         = local_z * kArtPixelsPerTerrainVoxel;
        const std::size_t cell                  = static_cast<std::size_t>(cell_z * kRoomW + cell_x);
        const float x                           = (static_cast<float>(pixel.x) + 0.5f) * kPixel;
        const float z                           = (static_cast<float>(pixel.z) + 0.5f) * kPixel;
        push_voxel_top(
            vertices, pixel.x, pixel.z, support.level, support.source_projected ? support.level : 0.0f, room_art[cell],
            art_x, art_z, kArtPixelsPerTerrainVoxel,
            sample_shade(room_shading[cell], x - static_cast<float>(cell_x), z - static_cast<float>(cell_z)));
        constexpr int kTerrainVoxelsPerQuadrant = kTerrainVoxelsPerCell / 2;
        quadrant_emitted[cell * 4 + static_cast<std::size_t>((local_z / kTerrainVoxelsPerQuadrant) * 2 +
                                                             local_x / kTerrainVoxelsPerQuadrant)] = true;
    }
    stats.projected_area    = static_cast<float>(target_pixels) * kPixel * kPixel;
    stats.triangles         = target_pixels * 2;
    stats.clipped_quadrants = static_cast<int>(std::ranges::count(quadrant_emitted, true));
    stats.vertices          = static_cast<int>(vertices.size() - first_vertex);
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
        if (!support.close_unfacaded_edges) continue;
        const auto exact_art = std::ranges::find(room_tiles, static_cast<std::uint8_t>(support.wall_metatile));
        const std::optional<std::size_t> art_cell = local_cliff_art_cell(layout, support, room_tiles);
        if (!art_cell) {
            ++stats.missing_wall_art;
            continue;
        }
        if (exact_art == room_tiles.end()) ++stats.local_wall_art;
        const CellArt wall_art = room_art[*art_cell];
        const int edge_count   = static_cast<int>(support.outline.size());
        for (int edge = 0; edge < edge_count; ++edge) {
            if (support.edge_is_open(edge)) continue;
            const Point& source_start = support.outline[static_cast<std::size_t>(edge)];
            const Point& source_end   = support.outline[static_cast<std::size_t>((edge + 1) % edge_count)];
            const Point start         = support.world_point(source_start);
            const Point end           = support.world_point(source_end);
            const Point midpoint{.x = std::midpoint(start.x, end.x), .z = std::midpoint(start.z, end.z)};

            float adjacent_level  = 0.0f;
            bool hidden_by_higher = false;
            for (const TerrainSupport& other : layout.supports()) {
                if (&other == &support || !other.contains_world(midpoint.x, midpoint.z)) continue;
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
            if (facade_owner != nullptr) { skirt_top = facade_owner->bottom; }
            if (skirt_top <= adjacent_level + kTerrainGeometryEpsilon) continue;

            append_repeating_terrain_wall(vertices, start, end, adjacent_level, skirt_top, wall_art, shade);
            ++stats.edges;
        }
    }
    stats.vertices = static_cast<int>(vertices.size() - first_vertex);
    return stats;
}

} // namespace ffa::world
