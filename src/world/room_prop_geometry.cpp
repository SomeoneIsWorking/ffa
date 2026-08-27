#include "world/room_prop_geometry.h"

#include <algorithm>
#include <array>
#include <format>

#include "lucent/log.h"
#include "world/diorama_mesh.h"
#include "world/room_scenes.h"
#include "world/voxel_surface_mesh.h"

namespace ffa::world {

PropGeometryStats append_room_props(RoomMesh& mesh, std::span<const std::uint8_t> room_tiles,
                                    std::span<const CellArt> art, const VoxLibrary* models,
                                    std::span<const float> bg_palette_rgb, const RoomScene* room_scene) {
    PropGeometryStats stats;
    if (room_scene == nullptr) return stats;

    for (const RoomProp& prop : room_scene->props) {
        ++stats.model_requests;
        const int anchor = prop.cell_y * kRoomW + prop.cell_x;
        if (anchor < 0 || static_cast<std::size_t>(anchor) >= room_tiles.size() ||
            room_tiles[anchor] != prop.expected_metatile) {
            const int actual =
                anchor >= 0 && static_cast<std::size_t>(anchor) < room_tiles.size() ? room_tiles[anchor] : -1;
            lucent::warn("world", "prop ({},{}) expects metatile ${:02x}, found {} — model '{}' was not drawn",
                         prop.cell_x, prop.cell_y, prop.expected_metatile,
                         actual >= 0 ? std::format("${:02x}", actual) : "no cell", prop.spec.model);
            continue;
        }

        const VoxModel* model = models ? models->find(prop.spec.model) : nullptr;
        if (model == nullptr) {
            lucent::warn("world", "prop ({},{}) wants model '{}' and it did not load — nothing was drawn", prop.cell_x,
                         prop.cell_y, prop.spec.model);
            continue;
        }

        std::array<float, 12> resolved{};
        const float* game_colours = nullptr;
        if (prop.spec.paint == ShapeSpec::Paint::kGame) {
            int source = anchor;
            if (prop.spec.palette_metatile >= 0) {
                const auto found = std::ranges::find(room_tiles, prop.spec.palette_metatile);
                if (found == room_tiles.end()) {
                    lucent::error("world",
                                  "prop ({},{}) asks for palette=${:02x}, absent from this room — model '{}' was "
                                  "not drawn",
                                  prop.cell_x, prop.cell_y, prop.spec.palette_metatile, prop.spec.model);
                    continue;
                }
                source = static_cast<int>(found - room_tiles.begin());
            }
            if (art.size() < kRoomW * kRoomH || bg_palette_rgb.size() < 32 * 3) {
                lucent::error("world",
                              "prop ({},{}) uses paint=game without live room art/palettes — model '{}' "
                              "was not drawn",
                              prop.cell_x, prop.cell_y, prop.spec.model);
                continue;
            }
            const int palette = art[source].sub[0].palette & 7;
            std::copy_n(bg_palette_rgb.begin() + palette * 12, 12, resolved.begin());
            game_colours = resolved.data();
        }

        ShapeSpec placed = prop.spec;
        placed.lift += placed.level;
        if (anchor < static_cast<int>(mesh.cells.size())) {
            const auto& surface = mesh.cells[static_cast<std::size_t>(anchor)].surface;
            if (surface && surface->source_projected) {
                placed.offset_z += cliff_surface_height_at(*surface, 0.5f, 0.5f);
            }
        }
        int out_of_range = 0;
        const int emitted =
            emit_coloured_vox_model(mesh.model_vertices, *model, static_cast<float>(prop.cell_x),
                                    static_cast<float>(prop.cell_y), 1, 1, placed, game_colours, out_of_range);
        stats.model_faces += emitted;
        if (emitted > 0) ++stats.model_drawn;
        if (out_of_range > 0) {
            lucent::warn("world",
                         "prop model '{}' has {} voxel(s) outside paint=game indices 1..4 — those "
                         "voxels were left out",
                         prop.spec.model, out_of_range);
        }
    }
    return stats;
}

} // namespace ffa::world
