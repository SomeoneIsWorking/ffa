#include "world/terrain_facade_geometry.h"

#include <cmath>

#include "world/room_scene_geometry.h"

namespace ffa::world {
namespace {

void emit_art_segment(std::vector<Vertex>& vertices, const TerrainFacade& facade, std::span<const CellArt> art,
                      int columns, const TerrainFacadePoint& start, const TerrainFacadePoint& end, float shade,
                      TerrainFacadeGeometryStats& stats) {
    const float base[3]   = {start.x, facade.bottom, start.z};
    const float right[3]  = {end.x - start.x, 0.0f, end.z - start.z};
    const float up[3]     = {0.0f, facade.top - facade.bottom, 0.0f};
    const float length    = std::hypot(right[0], right[2]);
    const float normal[3] = {-right[2] / length, 0.0f, right[0] / length};
    push_standing_art(vertices, base, right, up, normal, art.data(), columns, facade.source_rows, shade);
    ++stats.segments;
    if (right[0] != 0.0f && right[2] != 0.0f) ++stats.diagonal_segments;
}

} // namespace

TerrainFacadeGeometryStats append_terrain_facades(std::vector<Vertex>& vertices, const TerrainLayout& layout,
                                                  std::span<const CellArt> art, float shade) {
    TerrainFacadeGeometryStats stats;
    const std::size_t first_vertex = vertices.size();
    for (const TerrainFacade& facade : layout.facades()) {
        std::vector<CellArt> block;
        block.reserve(static_cast<std::size_t>(facade.source_cols * facade.source_rows));
        for (int row = 0; row < facade.source_rows; ++row) {
            for (int col = 0; col < facade.source_cols; ++col) {
                const int source = (facade.source_y + row) * kRoomW + facade.source_x + col;
                block.push_back(art[static_cast<std::size_t>(source)]);
            }
        }

        if (facade.has_per_column_segments()) {
            std::vector<CellArt> strip;
            strip.reserve(static_cast<std::size_t>(facade.source_rows));
            for (int column = 0; column < facade.source_cols; ++column) {
                strip.clear();
                for (int row = 0; row < facade.source_rows; ++row) {
                    strip.push_back(block[static_cast<std::size_t>(row * facade.source_cols + column)]);
                }
                emit_art_segment(vertices, facade, strip, 1, facade.path[static_cast<std::size_t>(column)],
                                 facade.path[static_cast<std::size_t>(column + 1)], shade, stats);
            }
        } else {
            emit_art_segment(vertices, facade, block, facade.source_cols, facade.path.front(), facade.path.back(),
                             shade, stats);
        }
        ++stats.facades;
        stats.source_cells += facade.source_cols * facade.source_rows;
    }
    stats.vertices = static_cast<int>(vertices.size() - first_vertex);
    return stats;
}

} // namespace ffa::world
