#include "world/room_patterns.h"

#include <algorithm>
#include <array>
#include <vector>

namespace ffa::world {
namespace {

bool is_cliff_face(TerrainClass terrain) {
    return terrain == TerrainClass::kVine || terrain == TerrainClass::kCliffWall ||
           terrain == TerrainClass::kCliffCornerW || terrain == TerrainClass::kCliffCornerE;
}

} // namespace

TerrainClass classify_metatile(int map, std::uint8_t metatile) {
    // Map $00 and $01: Overworld outdoor maps
    if (map == 0x00 || map == 0x01) {
        switch (metatile) {
#define FFA_OUTDOOR_METATILE(value, terrain_class)                                                                     \
    case value: return TerrainClass::terrain_class;
#include "world/outdoor_metatile_classes.def"
#undef FFA_OUTDOOR_METATILE
        default: return TerrainClass::kUnknown;
        }
    }

    // Town and interior tilesets (maps 0x0e, 0x0f, etc.)
    if (map == 0x0e || map == 0x0f) {
        switch (metatile) {
        case 0x1c:
        case 0x37:
        case 0x47: return TerrainClass::kTree;
        case 0x35:
        case 0x36: return TerrainClass::kBush;
        default: break;
        }
    }

    return TerrainClass::kUnknown;
}

std::vector<std::string> pattern_model_names() {
    return {
        "conifer", "broadleaf", "bush", "barrels", "fence",
    };
}

RoomScene synthesize_room_scene(int map, int room_x, int room_y, std::span<const std::uint8_t> room_tiles,
                                const RomData* rom) {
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

    std::vector<std::uint8_t> north_room;
    if (rom != nullptr && room_y > 0) {
        std::string error;
        north_room = rom->room_grid(map, room_x, room_y - 1, error);
    }
    const auto terrain_north_of = [&](int x, int y) {
        if (y > 0) return classes[static_cast<std::size_t>((y - 1) * kRoomW + x)];
        if (north_room.size() == kRoomW * kRoomH) {
            return classify_metatile(map, north_room[static_cast<std::size_t>((kRoomH - 1) * kRoomW + x)]);
        }
        return TerrainClass::kUnknown;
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
            if (is_cliff_face(tc) && !is_cliff_face(terrain_north_of(x, y))) {
                const bool has_tree_above =
                    y > 0 && classes[static_cast<std::size_t>((y - 1) * kRoomW + x)] == TerrainClass::kTree;
                const int tree_metatile =
                    has_tree_above ? room_tiles[static_cast<std::size_t>((y - 1) * kRoomW + x)] : -1;

                ShapeSpec spec;
                // A detected cliff cell is a wall, not one half of the old two-cell landmark
                // sculpture. Reusing those dense room-specific models here stamped 32-pixel-wide
                // geometry into a 16-pixel cell, leaving half outside its paint footprint and
                // emitting millions of vertices across the connected-world stream.
                spec.shape  = Shape::kUpright;
                spec.facing = Facing::kZPlus;
                spec.depth  = 1.0f;
                spec.height = 1.0f;
                spec.level  = 0.0f;
                spec.group  = "pattern_cliff_row_" + std::to_string(y);
                // The original cliff cell remains on the map plane beneath the shallow upright.
                // Replacing it with generic grass erased the very contour the voxel form is meant
                // to preserve. A same-cell prop supplies tree volume without raising world space.

                scene.cells[idx] = RoomPlacement{mt, std::move(spec)};

                // ── The Canonical Pattern: Tree above Cliff collapses into Cliff Wall + Level 1 Tree Prop ──
                if (has_tree_above) {
                    RoomProp prop;
                    prop.cell_x                = x;
                    prop.cell_y                = y;
                    prop.expected_metatile     = mt;
                    prop.spec.shape            = Shape::kModel;
                    prop.spec.model            = (tree_metatile == 0x47) ? "broadleaf" : "conifer";
                    prop.spec.paint            = ShapeSpec::Paint::kGame;
                    prop.spec.palette_metatile = tree_metatile;
                    prop.spec.level            = 0.0f;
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
                spec.floor_metatile = nearest_ground(x, y);
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Barrels
            if (tc == TerrainClass::kBarrels) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = "barrels";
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
                spec.floor_metatile = nearest_ground(x, y);
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Cliff shadows remain the game's flat source art. They describe the contour's visual
            // footprint, not a second geometry system to bleach into generic grass.
        }
    }

    return scene;
}

} // namespace ffa::world
