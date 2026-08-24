#include "world/terrain_polygon.h"

#include <cmath>
#include <cstdint>
#include <utility>

namespace ffa::world {
namespace {

enum class ClipAxis : std::uint8_t { kX, kZ };

float coordinate(const TerrainFacadePoint& point, ClipAxis axis) { return axis == ClipAxis::kX ? point.x : point.z; }

TerrainFacadePoint intersect_boundary(const TerrainFacadePoint& a, const TerrainFacadePoint& b, ClipAxis axis,
                                      float boundary) {
    const float from = coordinate(a, axis);
    const float to   = coordinate(b, axis);
    const float t    = (boundary - from) / (to - from);
    return {.x = std::lerp(a.x, b.x, t), .z = std::lerp(a.z, b.z, t)};
}

std::vector<TerrainFacadePoint> clip_half_plane(std::span<const TerrainFacadePoint> input, ClipAxis axis,
                                                float boundary, bool keep_greater) {
    std::vector<TerrainFacadePoint> output;
    if (input.empty()) return output;
    output.reserve(input.size() + 1);
    const auto inside = [&](const TerrainFacadePoint& point) {
        const float value = coordinate(point, axis);
        return keep_greater ? value >= boundary - kTerrainGeometryEpsilon : value <= boundary + kTerrainGeometryEpsilon;
    };

    TerrainFacadePoint previous = input.back();
    bool previous_inside        = inside(previous);
    for (const TerrainFacadePoint& current : input) {
        const bool current_inside = inside(current);
        if (previous_inside != current_inside) output.push_back(intersect_boundary(previous, current, axis, boundary));
        if (current_inside) output.push_back(current);
        previous        = current;
        previous_inside = current_inside;
    }
    return output;
}

bool same_point(const TerrainFacadePoint& a, const TerrainFacadePoint& b) {
    return std::abs(a.x - b.x) <= kTerrainGeometryEpsilon && std::abs(a.z - b.z) <= kTerrainGeometryEpsilon;
}

void remove_duplicate_vertices(std::vector<TerrainFacadePoint>& polygon) {
    if (polygon.empty()) return;
    std::vector<TerrainFacadePoint> unique;
    unique.reserve(polygon.size());
    for (const TerrainFacadePoint& point : polygon) {
        if (unique.empty() || !same_point(unique.back(), point)) unique.push_back(point);
    }
    if (unique.size() > 1 && same_point(unique.front(), unique.back())) unique.pop_back();
    polygon = std::move(unique);
}

} // namespace

float terrain_polygon_signed_twice_area(std::span<const TerrainFacadePoint> polygon) {
    float area = 0.0f;
    for (std::size_t i = 0; i < polygon.size(); ++i) {
        const TerrainFacadePoint& a = polygon[i];
        const TerrainFacadePoint& b = polygon[(i + 1) % polygon.size()];
        area += a.x * b.z - b.x * a.z;
    }
    return area;
}

std::vector<TerrainFacadePoint> clip_terrain_polygon_to_rectangle(std::span<const TerrainFacadePoint> polygon, float x0,
                                                                  float z0, float x1, float z1) {
    std::vector<TerrainFacadePoint> clipped(polygon.begin(), polygon.end());
    clipped = clip_half_plane(clipped, ClipAxis::kX, x0, true);
    clipped = clip_half_plane(clipped, ClipAxis::kX, x1, false);
    clipped = clip_half_plane(clipped, ClipAxis::kZ, z0, true);
    clipped = clip_half_plane(clipped, ClipAxis::kZ, z1, false);
    remove_duplicate_vertices(clipped);
    return clipped;
}

} // namespace ffa::world
