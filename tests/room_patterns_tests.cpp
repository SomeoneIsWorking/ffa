#include <algorithm>
#include <cmath>
#include <format>
#include <print>
#include <string_view>
#include <utility>
#include <vector>

#include "world/diorama_mesh.h"
#include "world/room_patterns.h"
#include "world/terrain_layout.h"
#include "world/vox_model.h"

namespace {
int g_checks = 0, g_failures = 0;
void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) {
        ++g_failures;
        std::println("FAIL  {}", what);
    }
}
} // namespace

int main() {
    using namespace ffa::world;

    // ── 1. Metatile semantic classification ─────────────────────────────────────────────────────
    check(classify_metatile(0x00, 0x37) == TerrainClass::kTree, "$37 is classified as Tree on map $00");
    check(classify_metatile(0x00, 0x47) == TerrainClass::kTree, "$47 is classified as Tree on map $00");
    check(classify_metatile(0x00, 0x51) == TerrainClass::kCliffWall, "$51 is classified as CliffWall on map $00");
    check(classify_metatile(0x00, 0x41) == TerrainClass::kCliffCornerW, "$41 is classified as CliffCornerW on map $00");
    check(classify_metatile(0x00, 0x42) == TerrainClass::kCliffCornerE, "$42 is classified as CliffCornerE on map $00");
    check(classify_metatile(0x00, 0x69) == TerrainClass::kCliffShadow, "$69 is classified as CliffShadow on map $00");
    check(classify_metatile(0x00, 0x6e) == TerrainClass::kCliffShadow, "$6e is classified as CliffShadow on map $00");
    check(classify_metatile(0x00, 0x35) == TerrainClass::kBush, "$35 is classified as Bush on map $00");
    check(classify_metatile(0x00, 0x4f) == TerrainClass::kBarrels, "$4f is classified as Barrels on map $00");
    check(classify_metatile(0x00, 0x5d) == TerrainClass::kFence, "$5d is classified as Fence on map $00");
    check(classify_metatile(0x00, 0x00) == TerrainClass::kWalkableGround, "$00 is classified as WalkableGround");
    check(classify_metatile(0x00, 0x03) == TerrainClass::kWater, "$03 is classified as Water");

    // ── 2. The Canonical Pattern: Tree above Cliff collapses into Cliff Wall + Level 1 Tree Prop ──
    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        // Column 0: (0,0) = Tree ($37), (0,1) = Cliff ($51), (0,2) = Land ($00)
        tiles[0 * kRoomW + 0] = 0x37;
        tiles[1 * kRoomW + 0] = 0x51;
        tiles[2 * kRoomW + 0] = 0x00;

        const RoomScene scene = synthesize_room_scene(0x00, 5, 6, tiles);

        // (0,0) should be upper-terrace conifer tree at level 1.0
        const auto* tree_cell = scene.find(0, 0, 0x37);
        check(tree_cell != nullptr, "upper-terrace tree cell is populated");
        check(tree_cell && tree_cell->spec.shape == Shape::kModel && tree_cell->spec.model == "conifer" &&
                  tree_cell->spec.level == 1.0f && tree_cell->spec.paint == ShapeSpec::Paint::kGame,
              "upper-terrace tree is placed at level 1.0 with game palette");

        // (0,1) should be a cliff wall whose cap retains the detected tree artwork rather than
        // becoming an empty grass tile when the cliff footprint collapses into a wall.
        const auto* cliff_cell = scene.find(0, 1, 0x51);
        check(cliff_cell != nullptr, "cliff cell is populated");
        check(cliff_cell && cliff_cell->spec.shape == Shape::kUpright && cliff_cell->spec.facing == Facing::kZPlus &&
                  cliff_cell->spec.depth == 1.0f && cliff_cell->spec.floor_metatile == 0x37 &&
                  cliff_cell->spec.height == 1.0f && cliff_cell->spec.level == 1.0f,
              "Tree / Cliff / Land collapses into Tree / tree-on-cliff / Land");

        // scene.props should have automatically added the tree prop at (0,1) at level 1.0
        check(scene.props.size() == 1, "exactly one prop was synthesized");
        if (!scene.props.empty()) {
            const auto& prop = scene.props.front();
            check(prop.cell_x == 0 && prop.cell_y == 1 && prop.expected_metatile == 0x51,
                  "prop is placed at cell (0,1) expecting metatile $51");
            check(prop.spec.shape == Shape::kModel && prop.spec.model == "conifer" && prop.spec.level == 1.0f &&
                      prop.spec.paint == ShapeSpec::Paint::kGame && prop.spec.palette_metatile == 0x37 &&
                      prop.spec.height == 1.5f,
                  "prop is a level-1 conifer using the upper tree's $37 palette");
        }
    }

    {
        // A courtyard/path room can have no grass `$00` at all. Pattern objects must borrow the
        // ground that actually exists in that room instead of turning one hard-coded tile ID into
        // warning spam and an object-painted floor.
        std::array<std::uint8_t, kRoomW * kRoomH> tiles{};
        tiles.fill(0x24);
        tiles[3 * kRoomW + 4]     = 0x37;
        const RoomScene scene     = synthesize_room_scene(0x00, 3, 2, tiles);
        const RoomPlacement* tree = scene.find(4, 3, 0x37);
        check(tree && tree->spec.floor_metatile == 0x24,
              "pattern objects borrow the nearest real courtyard ground when `$00` is absent");
    }

    // ── 3. Grass above Cliff: Cliff wall with grass top, but NO tree prop ───────────────────────
    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        // Column 0: (0,0) = Grass ($00), (0,1) = Cliff ($51), (0,2) = Land ($00)
        tiles[0 * kRoomW + 0] = 0x00;
        tiles[1 * kRoomW + 0] = 0x51;
        tiles[2 * kRoomW + 0] = 0x00;

        const RoomScene scene = synthesize_room_scene(0x00, 5, 6, tiles);

        const auto* cliff_cell = scene.find(0, 1, 0x51);
        check(cliff_cell != nullptr, "cliff cell without tree above is populated");
        check(scene.props.empty(), "no tree prop is emitted when cliff does not have a tree above it");
    }

    // ── 4. Baked 2D Shadow Stripping Pattern ───────────────────────────────────────────────────
    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[2 * kRoomW + 2] = 0x69;
        tiles[3 * kRoomW + 1] = 0x6e;

        const RoomScene scene = synthesize_room_scene(0x00, 5, 6, tiles);
        const auto* shadow1   = scene.find(2, 2, 0x69);
        const auto* shadow2   = scene.find(1, 3, 0x6e);

        check(shadow1 && shadow1->spec.shape == Shape::kFlat && shadow1->spec.floor_metatile == 0x00,
              "$69 baked shadow is automatically replaced by live grass floor=$00");
        check(shadow2 && shadow2->spec.shape == Shape::kFlat && shadow2->spec.floor_metatile == 0x00,
              "$6e baked shadow is automatically replaced by live grass floor=$00");
    }

    // ── 5. End-to-end mesh synthesis with pattern-generated scene ──────────────────────────────
    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[0 * kRoomW + 0] = 0x37;
        tiles[1 * kRoomW + 0] = 0x51;
        tiles[2 * kRoomW + 0] = 0x00;

        std::vector<Metatile> metatiles(0x52);
        std::vector<CellArt> art(kRoomW * kRoomH);
        std::vector<std::uint8_t> tile_pixels(kBgAtlasCols * kBgAtlasRows * 8 * 8);
        art[0].sub[0].palette = 1;
        std::array<float, 32 * 3> palettes{};
        for (int i = 1 * 12; i < 2 * 12; i += 3) {
            palettes[i + 0] = 0.2f;
            palettes[i + 1] = 0.8f;
            palettes[i + 2] = 0.3f;
        }

        VoxLibrary models;
        std::string err;
        VoxModel conifer;
        check(read_vox("data/diorama/voxels/conifer.vox", conifer, err), "conifer.vox loads");
        models.insert("conifer", std::move(conifer));

        const RoomScene scene = synthesize_room_scene(0x00, 5, 6, tiles);
        const RoomMesh mesh =
            build_room_mesh(tiles, metatiles, art, nullptr, 0x00, tile_pixels, 0.0f, &models, palettes, &scene);

        check(mesh.model_requests == 2 && mesh.model_drawn == 2,
              "synthesized room mesh draws the upper tree and tree-on-cliff prop as models");
        check(mesh.model_faces > 0 && mesh.vertices.size() == kRoomW * kRoomH * 4 * 6 + 4 * 6,
              "the collapsed cliff is one upright textured wall over the room's ground quads");
        const auto wall_vertex = [](const Vertex& vertex) {
            return vertex.nz > 0.9f && std::abs(vertex.z - 2.0f) < 0.001f;
        };
        check(std::ranges::count_if(mesh.vertices, wall_vertex) == 4 * 6 &&
                  std::ranges::any_of(
                      mesh.vertices,
                      [&](const Vertex& vertex) { return wall_vertex(vertex) && std::abs(vertex.y) < 0.001f; }) &&
                  std::ranges::any_of(
                      mesh.vertices,
                      [&](const Vertex& vertex) { return wall_vertex(vertex) && std::abs(vertex.y - 1.0f) < 0.001f; }),
              "the cliff has a full-height fixed wall in the terrain stream submitted to the shadow pass");
        check(!mesh.model_vertices.empty(), "model vertices are generated from synthesized pattern scene");
        check(std::ranges::any_of(mesh.model_vertices, [](const ModelVertex& vertex) { return vertex.z < 1.0f; }) &&
                  std::ranges::any_of(mesh.model_vertices, [](const ModelVertex& vertex) { return vertex.z > 1.0f; }),
              "tree model geometry occupies both the original tree cell and collapsed cliff cell");
    }

    // ── 6. Long cliffs retain their authored multi-level topology and climb projection ──────────
    {
        TerrainLayoutLibrary terrain_library;
        std::string terrain_error;
        check(terrain_library.load("data/diorama/terrain", terrain_error),
              std::format("authored terrain layouts load: {}", terrain_error));
        const TerrainLayout* terrain = terrain_library.find(0x00, 7, 5);
        check(terrain != nullptr, "map $00 room (7,5) has authored long-cliff topology");
        if (terrain != nullptr) {
            check(terrain->cell_level(0, 0) == 4.0f && terrain->cell_level(7, 2) == 3.0f &&
                      terrain->cell_level(0, 7) == 0.0f && terrain->cell_level(9, 7) == 1.0f &&
                      !terrain->cell_level(9, 0),
                  "the room retains distinct 0/1/3/4/5 terrain levels instead of one binary upper terrace");
            check(terrain->facades().size() == 4 && terrain->facades().front().source_rows == 3 &&
                      terrain->facades().front().bottom == 0.0f && terrain->facades().front().top == 4.0f,
                  "the three-row western source strip is one four-level facade, not three independent walls");
            const auto& upper_corner = terrain->facades()[2];
            const auto& lower_corner = terrain->facades()[3];
            check(upper_corner.has_per_column_segments() && upper_corner.path.size() == 4 &&
                      std::abs(upper_corner.path.back().x - 10.0f) < 0.001f &&
                      std::abs(upper_corner.path.back().z - 3.5f) < 0.001f && lower_corner.has_per_column_segments() &&
                      lower_corner.path.size() == 5 && std::abs(lower_corner.path[3].x - 9.0f) < 0.001f &&
                      std::abs(lower_corner.path[3].z - 5.5f) < 0.001f &&
                      std::abs(lower_corner.path.back().z - 4.5f) < 0.001f,
                  "the eastern source columns retain straight faces, angled corners, and side returns");
            check(terrain->climbs().size() == 5, "all five authored room (7,5) climb links are retained");

            const auto midpoint = terrain->project_climb(2.5f, 1.5f);
            check(midpoint && midpoint->climbing && std::abs(midpoint->x - 2.5f) < 0.001f &&
                      std::abs(midpoint->y - 2.0f) < 0.001f && std::abs(midpoint->z - 2.5f) < 0.001f,
                  "guest movement through the long vine maps vertically at its fixed world cliff plane");

            const std::array<std::uint8_t, kRoomW * kRoomH> tiles = {} /* taken out of the history: it was the ROM's */;
            const RoomScene pattern = synthesize_room_scene(0x00, 7, 5, tiles);
            std::vector<Metatile> metatiles(0x65);
            std::vector<CellArt> art(kRoomW * kRoomH);
            VoxLibrary terrain_models;
            VoxModel terrain_conifer;
            std::string terrain_model_error;
            check(read_vox("data/diorama/voxels/conifer.vox", terrain_conifer, terrain_model_error),
                  "long-cliff fixture conifer model loads");
            terrain_models.insert("conifer", std::move(terrain_conifer));
            std::array<float, 32 * 3> terrain_palettes{};
            const RoomMesh old_binary = build_room_mesh(tiles, metatiles, art, nullptr, 0x00, {}, 0.0f, &terrain_models,
                                                        terrain_palettes, &pattern);
            const RoomMesh authored   = build_room_mesh(tiles, metatiles, art, nullptr, 0x00, {}, 0.0f, &terrain_models,
                                                        terrain_palettes, &pattern, terrain);
            check(std::abs(old_binary.walk_height_at(0.5f, 0.5f) - 1.0f) < 0.001f &&
                      std::abs(authored.walk_height_at(0.5f, 0.5f) - 4.0f) < 0.001f,
                  "the former one-level cliff model fails the real room's level-four western terrace");

            check(authored.terrain_facades == 4 && authored.terrain_facade_segments == 9 &&
                      authored.terrain_facade_source_cells == 39 && authored.terrain_facade_vertices == 39 * 4 * 6,
                  "the terrain mesh consumes all 39 source cells once across the four paths and nine segments");
            check(authored.terrain_diagonal_facade_segments == 2,
                  "the authored mesh contains both diagonal cliff-corner segments from the source image");

            const ActorSprite player  = {.screen_x = 40, .screen_y = 8, .player = true};
            const SpriteBatch sprites = build_actor_sprite_batch(std::span(&player, 1), false, &authored);
            check(sprites.player_found && std::abs(sprites.player_x - 2.5f) < 0.001f &&
                      std::abs(sprites.player_z - 2.5f) < 0.001f && !sprites.vertices.empty() &&
                      std::abs(sprites.vertices.front().y - 2.0f) < 0.001f &&
                      std::abs(sprites.vertices.front().z - 2.5f) < 0.001f,
                  "actor feet and the player camera anchor consume the same guest-to-world climb projection");
        }
    }

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
