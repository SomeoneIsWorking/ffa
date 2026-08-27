#include "world/room_scene_geometry.h"

#include <algorithm>

#include "lucent/log.h"
#include "world/terrain_support_geometry.h"

namespace ffa::world {
namespace {

void push_quad(std::vector<Vertex>& out, const float points[4][3], const float normal[3], const CellArt::Sub& art,
               float shade, bool camera_facing, float centre_x) {
    float u0 = (art.tile % kBgAtlasCols) / static_cast<float>(kBgAtlasCols) + kBgHalfTexelU;
    float u1 = u0 + 1.0f / kBgAtlasCols - 2.0f * kBgHalfTexelU;
    float v0 = (art.tile / kBgAtlasCols) / static_cast<float>(kBgAtlasRows) + kBgHalfTexelV;
    float v1 = v0 + 1.0f / kBgAtlasRows - 2.0f * kBgHalfTexelV;
    if (art.flip_x) std::swap(u0, u1);
    if (art.flip_y) std::swap(v0, v1);
    const float uv[4][2] = {{u0, v0}, {u0, v1}, {u1, v1}, {u1, v0}};
    for (const int i : {0, 1, 2, 0, 2, 3}) {
        const float offset = camera_facing ? points[i][0] - centre_x : 0.0f;
        out.push_back({camera_facing ? centre_x : points[i][0], points[i][1], points[i][2], normal[0], normal[1],
                       normal[2], uv[i][0], uv[i][1], static_cast<float>(art.palette), shade, offset,
                       camera_facing ? 1.0f : 0.0f});
    }
}

} // namespace

void push_standing_art(std::vector<Vertex>& out, const float base[3], const float right[3], const float up[3],
                       const float normal[3], const CellArt* art, int cols, int rows, float shade, bool camera_facing) {
    const float du = 1.0f / (cols * 2), dv = 1.0f / (rows * 2);
    const auto at = [&](float u, float v, float point[3]) {
        for (int i = 0; i < 3; ++i) point[i] = base[i] + right[i] * u + up[i] * v;
    };
    for (int cell = 0; cell < cols * rows; ++cell) {
        const int cell_x = cell % cols, cell_y = cell / cols;
        for (int quadrant = 0; quadrant < 4; ++quadrant) {
            const int sx     = cell_x * 2 + quadrant % 2;
            const int sy     = cell_y * 2 + quadrant / 2;
            const float left = sx * du, right_uv = left + du;
            const float top = 1.0f - sy * dv, bottom = top - dv;
            float points[4][3];
            at(left, top, points[0]);
            at(left, bottom, points[1]);
            at(right_uv, bottom, points[2]);
            at(right_uv, top, points[3]);
            push_quad(out, points, normal, art[cell].sub[quadrant], shade, camera_facing, base[0] + right[0] * 0.5f);
        }
    }
}

void apply_manual_levels(RoomMesh& mesh) {
    for (int cell_y = 0; cell_y < kRoomH; ++cell_y) {
        for (int cell_x = 0; cell_x < kRoomW; ++cell_x) {
            const float level = mesh.cells[cell_y * kRoomW + cell_x].spec.level;
            const bool support_owns_cell =
                mesh.terrain_layout &&
                std::ranges::any_of(mesh.terrain_layout->supports(), [&](const TerrainSupport& support) {
                    return support.level == level && terrain_support_owns_cell(support, cell_x, cell_y);
                });
            if (support_owns_cell) continue;
            for (int pixel_y = 0; pixel_y < kVoxelsPerCell; ++pixel_y) {
                for (int pixel_x = 0; pixel_x < kVoxelsPerCell; ++pixel_x) {
                    const int x = cell_x * kVoxelsPerCell + pixel_x;
                    const int y = cell_y * kVoxelsPerCell + pixel_y;
                    const float height =
                        mesh.cells[cell_y * kRoomW + cell_x].surface
                            ? cliff_surface_height_at(*mesh.cells[cell_y * kRoomW + cell_x].surface,
                                                      (static_cast<float>(pixel_x) + 0.5f) / kVoxelsPerCell,
                                                      (static_cast<float>(pixel_y) + 0.5f) / kVoxelsPerCell)
                            : level;
                    mesh.walk_surface[static_cast<std::size_t>(y) * RoomMesh::kSurfaceW + x] = height;
                }
            }
        }
    }
    if (!mesh.terrain_layout) return;
    for (int pixel_y = 0; pixel_y < RoomMesh::kSurfaceH; ++pixel_y) {
        for (int pixel_x = 0; pixel_x < RoomMesh::kSurfaceW; ++pixel_x) {
            const float x                      = (static_cast<float>(pixel_x) + 0.5f) / kVoxelsPerCell;
            const float z                      = (static_cast<float>(pixel_y) + 0.5f) / kVoxelsPerCell;
            const std::optional<float> support = mesh.terrain_layout->support_height_at(x, z);
            if (!support) continue;
            float& height = mesh.walk_surface[static_cast<std::size_t>(pixel_y) * RoomMesh::kSurfaceW + pixel_x];
            height        = std::max(height, *support);
        }
    }
}

namespace {

void append_manual_edges(RoomMesh& mesh, std::span<const CellArt> art, float shade) {
    if (art.size() < kRoomW * kRoomH) return;
    for (int cell_y = 0; cell_y < kRoomH; ++cell_y) {
        for (int cell_x = 0; cell_x < kRoomW; ++cell_x) {
            const int index       = cell_y * kRoomW + cell_x;
            const ShapeSpec& spec = mesh.cells[index].spec;
            if (spec.extra_edges == ShapeSpec::kNoEdge) continue;
            const float height      = spec.height > 0.0f ? spec.height : 1.0f;
            const float up[3]       = {0.0f, height, 0.0f};
            const CellArt* edge_art = &art[index];
            if (spec.edge_metatile >= 0) {
                edge_art = nullptr;
                for (int candidate = 0; candidate < kRoomW * kRoomH; ++candidate) {
                    if (mesh.cells[candidate].metatile == spec.edge_metatile) {
                        edge_art = &art[candidate];
                        break;
                    }
                }
                if (edge_art == nullptr) {
                    lucent::warn("world",
                                 "cell ({},{}) asks for explicit edge artwork ${:02x}, but none of the {} room "
                                 "cells uses that metatile; its side closure was not drawn",
                                 cell_x, cell_y, spec.edge_metatile, kRoomW * kRoomH);
                    continue;
                }
            }
            if ((spec.extra_edges & ShapeSpec::kEastEdge) != 0) {
                const float base[3]   = {static_cast<float>(cell_x + 1), spec.lift, static_cast<float>(cell_y)};
                const float right[3]  = {0.0f, 0.0f, 1.0f};
                const float normal[3] = {1.0f, 0.0f, 0.0f};
                push_standing_art(mesh.vertices, base, right, up, normal, edge_art, 1, 1, shade);
            }
            if ((spec.extra_edges & ShapeSpec::kWestEdge) != 0) {
                const float base[3]   = {static_cast<float>(cell_x), spec.lift, static_cast<float>(cell_y + 1)};
                const float right[3]  = {0.0f, 0.0f, -1.0f};
                const float normal[3] = {-1.0f, 0.0f, 0.0f};
                push_standing_art(mesh.vertices, base, right, up, normal, edge_art, 1, 1, shade);
            }
        }
    }
}

void append_manual_depth_returns(RoomMesh& mesh, std::span<const CellArt> art, float shade) {
    if (art.size() < kRoomW * kRoomH) return;
    std::array<bool, kRoomW * kRoomH> handled{};
    for (int start = 0; start < kRoomW * kRoomH; ++start) {
        const ShapeSpec& spec = mesh.cells[start].spec;
        if (handled[start] || spec.depth_returns == ShapeSpec::kNoEdge) continue;

        const int object = mesh.cells[start].object;
        int min_x = kRoomW, max_x = -1, min_y = kRoomH, max_y = -1;
        for (int i = 0; i < kRoomW * kRoomH; ++i) {
            if (mesh.cells[i].object != object) continue;
            handled[i] = true;
            min_x      = std::min(min_x, i % kRoomW);
            max_x      = std::max(max_x, i % kRoomW);
            min_y      = std::min(min_y, i / kRoomW);
            max_y      = std::max(max_y, i / kRoomW);
        }
        if (max_x < min_x || max_y < min_y) continue;

        const int rows    = max_y - min_y + 1;
        const float front = min_y + spec.depth * rows;
        const float back  = min_y + spec.return_depth * rows;
        const float up[3] = {0.0f, (spec.height > 0.0f ? spec.height : 1.0f) * rows, 0.0f};
        const auto emit   = [&](bool east) {
            std::vector<CellArt> strip(static_cast<std::size_t>(rows));
            const int source_x = east ? max_x : min_x;
            for (int row = 0; row < rows; ++row) strip[row] = art[(min_y + row) * kRoomW + source_x];

            const float x         = east ? static_cast<float>(max_x + 1) : static_cast<float>(min_x);
            const float base[3]   = {x, spec.lift, east ? front : back};
            const float right[3]  = {0.0f, 0.0f, east ? back - front : front - back};
            const float normal[3] = {east ? 1.0f : -1.0f, 0.0f, 0.0f};
            push_standing_art(mesh.vertices, base, right, up, normal, strip.data(), 1, rows, shade);
        };
        if ((spec.depth_returns & ShapeSpec::kEastEdge) != 0) emit(true);
        if ((spec.depth_returns & ShapeSpec::kWestEdge) != 0) emit(false);
    }
}

} // namespace

void append_manual_scene_finishes(RoomMesh& mesh, std::span<const CellArt> art, float shade) {
    append_manual_edges(mesh, art, shade);
    append_manual_depth_returns(mesh, art, shade);
}

} // namespace ffa::world
