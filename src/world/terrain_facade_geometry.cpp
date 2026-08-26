#include "world/terrain_facade_geometry.h"

#include "world/terrain_wall_geometry.h"

namespace ffa::world {
namespace {

void emit_art_segment(std::vector<Vertex>& vertices, const TerrainFacade& facade, std::span<const CellArt> art,
                      int columns, const TerrainFacadePoint& start, const TerrainFacadePoint& end, float shade,
                      TerrainFacadeGeometryStats& stats) {
    append_terrain_wall(vertices, start, end, facade.bottom, facade.top, art, columns, facade.source_rows, shade);
    ++stats.segments;
    if (start.x != end.x && start.z != end.z) ++stats.diagonal_segments;
}

} // namespace

TerrainFacadeGeometryStats append_terrain_facades(std::vector<Vertex>& vertices, const TerrainLayout& layout,
                                                  std::span<const CellArt> art, float shade) {
    TerrainFacadeGeometryStats stats;
    const std::size_t first_vertex = vertices.size();
    if (layout.backdrop() && art.size() >= static_cast<std::size_t>(kRoomW * kRoomH)) {
        const TerrainBackdrop& backdrop = *layout.backdrop();
        const float row_height          = (backdrop.top - backdrop.bottom) / static_cast<float>(kRoomH);
        for (int row = 0; row < kRoomH; ++row) {
            for (int column = 0; column < kRoomW; ++column) {
                if (layout.cell_level(column, row) || layout.facade_at_source_cell(column, row) != nullptr) continue;
                const float top = backdrop.top - static_cast<float>(row) * row_height;
                const TerrainFacadePoint start{static_cast<float>(column), backdrop.z};
                const TerrainFacadePoint end{static_cast<float>(column + 1), backdrop.z};
                const CellArt& cell = art[static_cast<std::size_t>(row * kRoomW + column)];
                append_terrain_wall(vertices, start, end, top - row_height, top, std::span(&cell, 1), 1, 1, shade);
                ++stats.backdrop_cells;
                ++stats.segments;
            }
        }
        stats.backdrops = 1;
    }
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
