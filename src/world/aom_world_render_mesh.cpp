#include "world/aom_world_render_mesh.h"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace ffa::world {
namespace {

AomWorldPoint normal_for(const AomVisualTriangle& triangle) {
    const AomWorldPoint u{triangle.points[1].x - triangle.points[0].x, triangle.points[1].y - triangle.points[0].y,
                          triangle.points[1].z - triangle.points[0].z};
    const AomWorldPoint v{triangle.points[2].x - triangle.points[0].x, triangle.points[2].y - triangle.points[0].y,
                          triangle.points[2].z - triangle.points[0].z};
    AomWorldPoint normal{u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x};
    const float length = std::sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z);
    if (length <= 1.0e-7f) return {};
    normal.x /= length;
    normal.y /= length;
    normal.z /= length;
    if (normal.y < 0.0f) {
        normal.x = -normal.x;
        normal.y = -normal.y;
        normal.z = -normal.z;
    }
    return normal;
}

} // namespace

AomWorldRenderMesh build_aom_world_render_mesh(const AomWorldGeometry& world, std::uint16_t center_room_x,
                                               std::uint16_t center_room_y, int radius,
                                               const AomSurfacePalette& palette) {
    if (radius < 0) throw std::invalid_argument("AoM render radius must be non-negative");
    AomWorldRenderMesh result;
    for (const AomWorldRoom& room : world.rooms()) {
        if (std::abs(static_cast<int>(room.x) - center_room_x) > radius ||
            std::abs(static_cast<int>(room.y) - center_room_y) > radius) {
            continue;
        }
        ++result.rooms;
        for (const AomVisualTriangle& triangle : world.visual_triangles(room)) {
            const AomWorldPoint normal = normal_for(triangle);
            if (normal == AomWorldPoint{}) continue;
            const float floor_weight = std::clamp(std::abs(normal.y), 0.0f, 1.0f);
            const std::array<float, 3> colour{std::lerp(palette.wall[0], palette.floor[0], floor_weight),
                                              std::lerp(palette.wall[1], palette.floor[1], floor_weight),
                                              std::lerp(palette.wall[2], palette.floor[2], floor_weight)};
            for (const AomWorldPoint& point : triangle.points) {
                result.mesh.model_vertices.push_back(
                    {point.x, point.y, point.z, normal.x, normal.y, normal.z, colour[0], colour[1], colour[2], 1.0f});
            }
            ++result.source_triangles;
        }
    }
    if (result.rooms == 0 || result.mesh.model_vertices.empty()) {
        throw std::runtime_error("AoM render window selected no geometry");
    }
    return result;
}

} // namespace ffa::world
