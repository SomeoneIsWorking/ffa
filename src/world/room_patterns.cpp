#include "world/room_patterns.h"

#include <algorithm>
#include <array>
#include <vector>

namespace ffa::world {

TerrainClass classify_metatile(int map, std::uint8_t metatile) {
    // Map $00 and $01: Overworld outdoor maps
    if (map == 0x00 || map == 0x01) {
        switch (metatile) {
        case 0x37: return TerrainClass::kTree; // Conifer
        case 0x47: return TerrainClass::kTree; // Broadleaf
        case 0x35:
        case 0x36: return TerrainClass::kBush;
        case 0x4f: return TerrainClass::kBarrels;
        case 0x5d:
        case 0x5e: return TerrainClass::kFence;
        case 0x51: return TerrainClass::kCliffWall;
        case 0x41: return TerrainClass::kCliffCornerW;
        case 0x42: return TerrainClass::kCliffCornerE;
        case 0x30:
        case 0x31:
        case 0x32:
        case 0x33:
        case 0x40:
        case 0x50:
        case 0x52:
        case 0x53:
        case 0x60:
        case 0x61:
        case 0x62:
        case 0x63: return TerrainClass::kCliffWall;
        case 0x69:
        case 0x6e: return TerrainClass::kCliffShadow;
        case 0x03:
        case 0x04:
        case 0x06:
        case 0x07:
        case 0x08:
        case 0x13:
        case 0x14:
        case 0x16:
        case 0x17:
        case 0x18:
        case 0x26:
        case 0x27:
        case 0x28:
        case 0x5b: return TerrainClass::kWater;
        case 0x00:
        case 0x05:
        case 0x0b:
        case 0x24:
        case 0x7c: return TerrainClass::kWalkableGround;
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
                                const RomData*) {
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

    // Phase 1: Determine elevation levels across the room grid.
    // A cliff wall separates the upper terrace (level 1.0 north) from lower ground (level 0.0 south).
    std::array<float, kRoomW * kRoomH> levels{};
    levels.fill(0.0f);

    for (int x = 0; x < kRoomW; ++x) {
        // Find the lowest cliff wall row in this column
        int cliff_y = -1;
        for (int y = kRoomH - 1; y >= 0; --y) {
            const TerrainClass tc = classes[static_cast<std::size_t>(y * kRoomW + x)];
            if (tc == TerrainClass::kCliffWall || tc == TerrainClass::kCliffCornerW ||
                tc == TerrainClass::kCliffCornerE) {
                cliff_y = y;
                break;
            }
        }
        if (cliff_y > 0) {
            for (int y = 0; y < cliff_y; ++y) { levels[static_cast<std::size_t>(y * kRoomW + x)] = 1.0f; }
        }
    }

    // Propagate level 1 across connected upper plateau columns where no cliff wall exists
    for (int pass = 0; pass < 2; ++pass) {
        for (int y = 0; y < kRoomH; ++y) {
            for (int x = 0; x < kRoomW; ++x) {
                const std::size_t idx = static_cast<std::size_t>(y * kRoomW + x);
                if (levels[idx] > 0.0f) continue;
                const TerrainClass tc = classes[idx];
                if (tc == TerrainClass::kCliffWall || tc == TerrainClass::kCliffCornerW ||
                    tc == TerrainClass::kCliffCornerE || tc == TerrainClass::kWater) {
                    continue;
                }
                // If adjacent upper cells on the same row are level 1, and this cell is north of any cliff
                const bool left_raised = (x > 0 && levels[static_cast<std::size_t>(y * kRoomW + x - 1)] > 0.0f);
                const bool right_raised =
                    (x + 1 < kRoomW && levels[static_cast<std::size_t>(y * kRoomW + x + 1)] > 0.0f);
                const bool below_is_cliff =
                    (y + 1 < kRoomH &&
                     (classes[static_cast<std::size_t>((y + 1) * kRoomW + x)] == TerrainClass::kCliffWall ||
                      classes[static_cast<std::size_t>((y + 1) * kRoomW + x)] == TerrainClass::kCliffCornerW ||
                      classes[static_cast<std::size_t>((y + 1) * kRoomW + x)] == TerrainClass::kCliffCornerE));
                if ((left_raised || right_raised) && below_is_cliff) { levels[idx] = 1.0f; }
            }
        }
    }

    // Objects need the room's actual ground art beneath them. `$00` is grass in some outdoor
    // rooms, but paths/courtyards legitimately contain no `$00`; treating one tile number as a
    // universal floor produced one warning per object and painted the object itself underneath.
    // Prefer the nearest classified ground at the same terrace level, then the nearest ground at
    // any level. If the room has none, leave the source cell visible and let authoring report it.
    const auto nearest_ground = [&](int from_x, int from_y, float level) {
        const auto find = [&](bool same_level) {
            int best_distance = kRoomW + kRoomH;
            int best_metatile = -1;
            for (int y = 0; y < kRoomH; ++y) {
                for (int x = 0; x < kRoomW; ++x) {
                    const std::size_t i = static_cast<std::size_t>(y * kRoomW + x);
                    if (classes[i] != TerrainClass::kWalkableGround) continue;
                    if (same_level && levels[i] != level) continue;
                    const int distance = std::abs(x - from_x) + std::abs(y - from_y);
                    if (distance >= best_distance) continue;
                    best_distance = distance;
                    best_metatile = room_tiles[i];
                }
            }
            return best_metatile;
        };
        const int same_level = find(true);
        return same_level >= 0 ? same_level : find(false);
    };

    // Phase 2: Evaluate spatial patterns and populate scene placements & props.
    for (int y = 0; y < kRoomH; ++y) {
        for (int x = 0; x < kRoomW; ++x) {
            const int i           = y * kRoomW + x;
            const std::size_t idx = static_cast<std::size_t>(i);
            const std::uint8_t mt = room_tiles[idx];
            const TerrainClass tc = classes[idx];
            const float cell_lvl  = levels[idx];

            // Pattern: Cliff Wall / Ledge / Corner
            if (tc == TerrainClass::kCliffWall || tc == TerrainClass::kCliffCornerW ||
                tc == TerrainClass::kCliffCornerE) {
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
                spec.level  = 1.0f;
                spec.group  = "pattern_cliff_row_" + std::to_string(y);
                // The raised ground quad is the wall cap. Tree / Cliff / Land becomes Tree /
                // tree-on-cliff / Land by retaining the tree artwork on that cap; the same-cell
                // prop below supplies the tree's authored volume.
                spec.floor_metatile = has_tree_above ? tree_metatile : nearest_ground(x, y, 1.0f);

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
                    prop.spec.level            = 1.0f;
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
                spec.floor_metatile = nearest_ground(x, y, cell_lvl);
                spec.level          = cell_lvl;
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
                spec.floor_metatile = nearest_ground(x, y, cell_lvl);
                spec.level          = cell_lvl;
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Barrels
            if (tc == TerrainClass::kBarrels) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = "barrels";
                spec.floor_metatile = nearest_ground(x, y, cell_lvl);
                spec.level          = cell_lvl;
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Fence
            if (tc == TerrainClass::kFence) {
                ShapeSpec spec;
                spec.shape          = Shape::kModel;
                spec.model          = "fence";
                spec.paint          = ShapeSpec::Paint::kGame;
                spec.floor_metatile = nearest_ground(x, y, cell_lvl);
                spec.level          = cell_lvl;
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Pattern: Baked 2D Cliff Shadows -> Replace with Clean Floor
            if (tc == TerrainClass::kCliffShadow) {
                ShapeSpec spec;
                spec.shape          = Shape::kFlat;
                spec.floor_metatile = nearest_ground(x, y, cell_lvl);
                spec.level          = cell_lvl;
                scene.cells[idx]    = RoomPlacement{mt, std::move(spec)};
                continue;
            }

            // Elevated plain ground (upper terrace cells without models)
            if (cell_lvl > 0.0f) {
                ShapeSpec spec;
                spec.shape       = Shape::kFlat;
                spec.level       = cell_lvl;
                scene.cells[idx] = RoomPlacement{mt, std::move(spec)};
            }
        }
    }

    return scene;
}

} // namespace ffa::world
