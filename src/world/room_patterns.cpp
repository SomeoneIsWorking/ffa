#include "world/room_patterns.h"

#include <algorithm>
#include <array>
#include <optional>
#include <utility>
#include <vector>

namespace ffa::world {

std::vector<std::string> pattern_model_names() {
    return {
        "conifer", "broadleaf", "bush", "barrels", "fence",
    };
}

RoomScene synthesize_room_scene(int map, int room_x, int room_y, std::span<const std::uint8_t> room_tiles,
                                const CliffEmbedding* embedding, const RoomScene* exact) {
    RoomScene scene;
    scene.map    = map;
    scene.room_x = room_x;
    scene.room_y = room_y;
    scene.source = RoomScene::Source::kPattern;

    if (room_tiles.size() < kRoomW * kRoomH) return scene;

    std::array<TerrainClass, kRoomW * kRoomH> classes{};
    for (int i = 0; i < kRoomW * kRoomH; ++i) {
        classes[static_cast<std::size_t>(i)] = classify_metatile(map, room_tiles[static_cast<std::size_t>(i)]);
    }
    if (embedding != nullptr) {
        for (int y = 0; y < kRoomH; ++y) {
            for (int x = 0; x < kRoomW; ++x) {
                if (const CliffSurfaceCell* surface = embedding->surface_at(room_x * kRoomW + x, room_y * kRoomH + y)) {
                    scene.surfaces[static_cast<std::size_t>(y * kRoomW + x)] = *surface;
                }
            }
        }
    }
    const auto surface_level = [&](std::size_t index) {
        return scene.surfaces[index] ? cliff_surface_height_at(*scene.surfaces[index], 0.5f, 0.5f) : 0.0f;
    };

    // Objects need the room's actual ground art beneath them. `$00` is grass in some outdoor
    // rooms, but paths/courtyards legitimately contain no `$00`; treating one tile number as a
    // universal floor produced one warning per object and painted the object itself underneath.
    // If the room has none, leave the source cell visible and let authoring report it.
    const auto nearest_ground = [&](int from_x, int from_y) {
        int best_distance = kRoomW + kRoomH;
        int best_metatile = -1;
        for (int y = 0; y < kRoomH; ++y) {
            for (int x = 0; x < kRoomW; ++x) {
                const std::size_t i = static_cast<std::size_t>(y * kRoomW + x);
                if (classes[i] != TerrainClass::kWalkableGround) continue;
                const int distance = std::abs(x - from_x) + std::abs(y - from_y);
                if (distance >= best_distance) continue;
                best_distance = distance;
                best_metatile = room_tiles[i];
            }
        }
        return best_metatile;
    };

    // Phase 2: Evaluate spatial patterns and populate scene placements & props.
    for (int y = 0; y < kRoomH; ++y) {
        for (int x = 0; x < kRoomW; ++x) {
            const int i           = y * kRoomW + x;
            const std::size_t idx = static_cast<std::size_t>(i);
            const std::uint8_t mt = room_tiles[idx];
            const TerrainClass tc = classes[idx];
            // Pattern: Cliff Wall / Ledge / Corner
            if (terrain_is_cliff_face(tc)) {
                const bool has_tree_above =
                    y > 0 && classes[static_cast<std::size_t>((y - 1) * kRoomW + x)] == TerrainClass::kTree;
                const int tree_metatile =
                    has_tree_above ? room_tiles[static_cast<std::size_t>((y - 1) * kRoomW + x)] : -1;

                // The cell's own Game Boy picture is deformed by `scene.surfaces`; no replacement
                // floor or second standing card is emitted. A same-cell prop still supplies tree
                // volume for the canonical tree-over-cliff composite.
                if (has_tree_above) {
                    RoomProp prop;
                    prop.cell_x                = x;
                    prop.cell_y                = y;
                    prop.expected_metatile     = mt;
                    prop.spec.shape            = Shape::kModel;
                    prop.spec.model            = (tree_metatile == 0x47) ? "broadleaf" : "conifer";
                    prop.spec.paint            = ShapeSpec::Paint::kGame;
                    prop.spec.palette_metatile = tree_metatile;
                    prop.spec.level            = surface_level(idx);
                    prop.spec.height           = 1.5f;
                    prop.spec.model_width      = 1.0f;
                    prop.spec.model_depth      = 1.0f;
                    scene.props.push_back(std::move(prop));
                }
                continue;
            }

            // Pattern: Tree (Standalone or Terrace Grove)
            if (tc == TerrainClass::kTree) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = (mt == 0x47) ? "broadleaf" : "conifer";
                spec.paint          = ShapeSpec::Paint::kGame;
                spec.floor_metatile = nearest_ground(x, y);
                spec.level          = surface_level(idx);
                spec.height         = 1.5f;
                spec.model_width    = 1.0f;
                spec.model_depth    = 1.0f;
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Bushes
            if (tc == TerrainClass::kBush) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = "bush";
                spec.paint          = ShapeSpec::Paint::kTile;
                spec.level          = surface_level(idx);
                spec.floor_metatile = nearest_ground(x, y);
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Barrels
            if (tc == TerrainClass::kBarrels) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = "barrels";
                spec.level          = surface_level(idx);
                spec.floor_metatile = nearest_ground(x, y);
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Fence
            if (tc == TerrainClass::kFence) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = "fence";
                spec.paint          = ShapeSpec::Paint::kGame;
                spec.level          = surface_level(idx);
                spec.floor_metatile = nearest_ground(x, y);
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Cliff shadows remain the game's flat source art. They describe the contour's visual
            // footprint, not a second geometry system to bleach into generic grass.
        }
    }

    if (exact == nullptr) return scene;
    RoomScene composed = *exact;
    composed.surfaces  = scene.surfaces;
    return composed;
}

} // namespace ffa::world
