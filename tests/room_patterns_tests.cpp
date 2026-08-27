#include <algorithm>
#include <cmath>
#include <format>
#include <print>
#include <string_view>
#include <utility>
#include <vector>

#include "world/actor_terrain.h"
#include "world/diorama_mesh.h"
#include "world/room_patterns.h"
#include "world/terrain_facade_geometry.h"
#include "world/terrain_layout.h"
#include "world/terrain_support_geometry.h"
#include "world/terrain_wall_geometry.h"
#include "world/vox_model.h"
#include "world/voxel_surface_mesh.h"

namespace {
int g_checks = 0, g_failures = 0;
void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) {
        ++g_failures;
        std::println("FAIL  {}", what);
    }
}

ffa::world::CliffEmbedding band_embedding(int first_row, int last_row) {
    std::array<std::uint8_t, ffa::world::kRoomW * ffa::world::kRoomH> transitions{};
    for (int z = first_row; z <= last_row; ++z) {
        for (int x = 0; x < ffa::world::kRoomW; ++x) {
            transitions[static_cast<std::size_t>(z * ffa::world::kRoomW + x)] = 1;
        }
    }
    ffa::world::CliffEmbedding embedding;
    std::string error;
    check(embedding.build(transitions, ffa::world::kRoomW, ffa::world::kRoomH, error),
          "synthetic connected cliff band builds");
    return embedding;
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
    check(classify_metatile(0x00, 0x34) == TerrainClass::kCliffWall, "$34 is classified as cliff facade on map $00");
    check(classify_metatile(0x00, 0x64) == TerrainClass::kCliffWall, "$64 is classified as cliff facade on map $00");
    check(classify_metatile(0x00, 0x69) == TerrainClass::kCliffShadow, "$69 is classified as CliffShadow on map $00");
    check(classify_metatile(0x00, 0x6e) == TerrainClass::kCliffShadow, "$6e is classified as CliffShadow on map $00");
    check(classify_metatile(0x00, 0x35) == TerrainClass::kBush, "$35 is classified as Bush on map $00");
    check(classify_metatile(0x00, 0x4f) == TerrainClass::kBarrels, "$4f is classified as Barrels on map $00");
    check(classify_metatile(0x00, 0x5d) == TerrainClass::kFence, "$5d is classified as Fence on map $00");
    check(classify_metatile(0x00, 0x00) == TerrainClass::kWalkableGround, "$00 is classified as WalkableGround");
    check(classify_metatile(0x00, 0x0b) == TerrainClass::kVine, "$0b is classified as Vine on map $00");
    check(classify_metatile(0x00, 0x03) == TerrainClass::kWater, "$03 is classified as Water");
    check(is_explicit_slope_metatile(0x00, 0x34) && is_explicit_slope_metatile(0x00, 0x69) &&
              !is_explicit_slope_metatile(0x00, 0x00) && !is_explicit_slope_metatile(0x0e, 0x69),
          "only the two outdoor source slope metatiles opt into slope geometry");

    // ── 2. Global plateau order is independent of pictured cliff depth ─────────────────────────
    {
        const std::array relations = {
            CliffRelation{.upper = 1, .lower = 0, .pictured_depth = 3},
            CliffRelation{.upper = 1, .lower = 2, .pictured_depth = 2},
            CliffRelation{.upper = 2, .lower = 0, .pictured_depth = 3},
        };
        std::vector<int> levels;
        std::string error;
        check(solve_plateau_levels(3, 0, relations, levels, error) && levels == std::vector<int>({0, 2, 1}),
              "the 3-direct versus 2+3 route becomes one consistent two-level partial order");

        const std::array cyclic = {
            CliffRelation{.upper = 1, .lower = 2, .pictured_depth = 1},
            CliffRelation{.upper = 2, .lower = 1, .pictured_depth = 1},
        };
        check(!solve_plateau_levels(3, 0, cyclic, levels, error) && error.contains("directed cycle"),
              "a genuinely non-embeddable ordering cycle is rejected instead of shortened away");

        const std::array orphaned = {
            CliffRelation{.upper = 1, .lower = 0, .pictured_depth = 1},
        };
        check(!solve_plateau_levels(3, 0, orphaned, levels, error) && error.contains("no descending ordering path"),
              "an unconstrained plateau is rejected instead of being assigned an invented level");
    }

    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        // Column 0: (0,0) = Tree ($37), (0,1) = Cliff ($51), (0,2) = Land ($00)
        tiles[0 * kRoomW + 0] = 0x37;
        tiles[1 * kRoomW + 0] = 0x51;
        tiles[2 * kRoomW + 0] = 0x00;

        const CliffEmbedding embedding = band_embedding(1, 1);
        const RoomScene scene          = synthesize_room_scene(0x00, 0, 0, tiles, &embedding);

        const auto* tree_cell = scene.find(0, 0, 0x37);
        check(tree_cell != nullptr, "tree cell north of a cliff is populated");
        check(tree_cell && tree_cell->spec.shape == Shape::kModel && tree_cell->spec.model == "conifer" &&
                  tree_cell->spec.level == 1.0f && tree_cell->spec.paint == ShapeSpec::Paint::kGame,
              "pattern synthesis places a tree at the globally embedded plateau level");

        const auto* cliff_cell = scene.find(0, 1, 0x51);
        check(cliff_cell == nullptr, "cliff art is not duplicated as a standing placement");
        const auto& cliff_surface = scene.surfaces[1 * kRoomW + 0];
        check(cliff_surface && cliff_surface->cliff && cliff_surface->heights == std::array{1.0f, 1.0f, 0.0f, 0.0f},
              "the cliff's source picture covers its complete connected one-level facade");

        check(scene.props.size() == 1, "exactly one prop was synthesized");
        if (!scene.props.empty()) {
            const auto& prop = scene.props.front();
            check(prop.cell_x == 0 && prop.cell_y == 1 && prop.expected_metatile == 0x51,
                  "prop is placed at cell (0,1) expecting metatile $51");
            check(prop.spec.shape == Shape::kModel && prop.spec.model == "conifer" && prop.spec.level == 0.5f &&
                      prop.spec.paint == ShapeSpec::Paint::kGame && prop.spec.palette_metatile == 0x37 &&
                      prop.spec.height == 1.5f,
                  "the tree-over-cliff prop follows the connected facade midpoint");
        }
    }

    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[1 * kRoomW + 3]          = 0x51;
        tiles[2 * kRoomW + 3]          = 0x64;
        tiles[1 * kRoomW + 4]          = 0x0b;
        tiles[2 * kRoomW + 4]          = 0x0b;
        const CliffEmbedding embedding = band_embedding(1, 2);
        const RoomScene scene          = synthesize_room_scene(0x00, 0, 0, tiles, &embedding);
        check(scene.find(3, 1, 0x51) == nullptr && scene.find(4, 1, 0x0b) == nullptr &&
                  scene.find(3, 2, 0x64) == nullptr && scene.find(4, 2, 0x0b) == nullptr,
              "every cliff and vine keeps its own source art instead of becoming a standing card");
        check(scene.surfaces[1 * kRoomW + 3]->heights == std::array{1.0f, 1.0f, 0.5f, 0.5f} &&
                  scene.surfaces[2 * kRoomW + 3]->heights == std::array{0.5f, 0.5f, 0.0f, 0.0f},
              "two pictured rows share one globally ordered elevation transition");
    }

    {
        const CliffEmbedding embedding = band_embedding(1, 5);
        const CliffSurfaceCell* north  = embedding.surface_at(3, 1);
        const CliffSurfaceCell* south  = embedding.surface_at(3, 5);
        check(north && south && std::abs(north->heights[0] - 1.0f) < 0.001f &&
                  std::abs(north->heights[2] - 0.8f) < 0.001f && std::abs(south->heights[0] - 0.2f) < 0.001f &&
                  std::abs(south->heights[2]) < 0.001f && embedding.stats().metric_conflicts == 1 &&
                  embedding.stats().profiled_cliff_cells == 50,
              "five pictured rows become one long continuous one-level facade, not five elevations");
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

        const CliffEmbedding embedding = band_embedding(1, 1);
        const RoomScene scene          = synthesize_room_scene(0x00, 0, 0, tiles, &embedding);

        const auto* cliff_cell = scene.find(0, 1, 0x51);
        check(cliff_cell == nullptr && scene.surfaces[1 * kRoomW + 0] && scene.surfaces[1 * kRoomW + 0]->cliff,
              "cliff cell without a tree is represented once by its source-art surface profile");
        check(scene.props.empty(), "no tree prop is emitted when cliff does not have a tree above it");
    }

    // ── 4. Baked 2D Shadow Stripping Pattern ───────────────────────────────────────────────────
    {
        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[2 * kRoomW + 2] = 0x69;
        tiles[3 * kRoomW + 1] = 0x6e;

        const CliffEmbedding embedding = band_embedding(2, 2);
        const RoomScene scene          = synthesize_room_scene(0x00, 0, 0, tiles, &embedding);
        const auto* shadow1            = scene.find(2, 2, 0x69);
        const auto* shadow2            = scene.find(1, 3, 0x6e);

        check(shadow1 == nullptr, "$69 cliff contour art remains on the source map plane");
        check(shadow2 == nullptr, "$6e cliff contour art remains on the source map plane");
        check(scene.surfaces[2 * kRoomW + 2] && scene.surfaces[2 * kRoomW + 2]->cliff &&
                  cliff_surface_is_sloped(*scene.surfaces[2 * kRoomW + 2]) && scene.surfaces[3 * kRoomW + 1] &&
                  !scene.surfaces[3 * kRoomW + 1]->cliff,
              "$69 uses its explicit source slope while ordinary $6e contour art stays flat");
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

        const CliffEmbedding embedding = band_embedding(1, 1);
        const RoomScene scene          = synthesize_room_scene(0x00, 0, 0, tiles, &embedding);
        const RoomMesh mesh =
            build_room_mesh(tiles, metatiles, art, nullptr, 0x00, tile_pixels, 0.0f, &models, palettes, &scene);

        check(mesh.model_requests == 2 && mesh.model_drawn == 2,
              "synthesized room mesh draws the upper tree and tree-on-cliff prop as models");
        check(mesh.model_faces > 0 && mesh.vertices.size() == kRoomW * kRoomH * 4 * 6,
              "the cliff ribbon replaces one ground quad without adding or removing a source cell");
        constexpr float kDiagonal = 0.70710678f;
        const auto cliff_vertex   = [&](const Vertex& vertex) {
            return std::abs(vertex.ny - kDiagonal) < 0.001f && std::abs(vertex.nz - kDiagonal) < 0.001f &&
                   vertex.x <= 1.0f && vertex.z >= 1.0f && vertex.z <= 2.0f;
        };
        check(std::ranges::count_if(mesh.vertices, cliff_vertex) >= 4 * 6 &&
                  std::ranges::any_of(
                      mesh.vertices,
                      [&](const Vertex& vertex) { return cliff_vertex(vertex) && std::abs(vertex.y) < 0.001f; }) &&
                  std::ranges::any_of(
                      mesh.vertices,
                      [&](const Vertex& vertex) { return cliff_vertex(vertex) && std::abs(vertex.y - 1.0f) < 0.001f; }),
              "the cliff's complete source picture lies on a one-cell incline submitted to the shadow pass");
        check(!mesh.model_vertices.empty(), "model vertices are generated from synthesized pattern scene");
        check(std::ranges::any_of(mesh.model_vertices, [](const ModelVertex& vertex) { return vertex.z < 1.0f; }) &&
                  std::ranges::any_of(mesh.model_vertices, [](const ModelVertex& vertex) { return vertex.z > 1.0f; }),
              "tree model geometry occupies both the original tree cell and collapsed cliff cell");
    }

    // ── 6. Support tessellation preserves the live art contract ────────────────────────────────
    {
        TerrainSupport support{
            .name          = "unit-square",
            .level         = 2.0f,
            .wall_metatile = 0x51,
            .outline       = {{0.0f, 0.0f}, {0.0f, 1.0f}, {1.0f, 1.0f}, {1.0f, 0.0f}},
            .open_edges    = {},
        };
        std::array<CellArt, kRoomW * kRoomH> support_art{};
        support_art[0].sub[0] = {.tile = 17, .palette = 5, .flip_x = true, .flip_y = true};
        std::array<TerrainShadeGrid, kRoomW * kRoomH> support_shading{};
        for (TerrainShadeGrid& grid : support_shading) grid.fill(0.75f);
        std::vector<Vertex> cap;
        const TerrainSupportGeometryStats stats =
            append_terrain_support_cap(cap, support, support_art, support_shading);
        const ModelTexel expected_origin_texel = texel_of(support_art[0], 0, 0);
        const auto origin =
            std::ranges::find_if(cap, [](const Vertex& vertex) { return vertex.x == 0.0f && vertex.z == 0.0f; });
        check(stats.complete_room_art && stats.complete_shading && std::abs(stats.projected_area - 1.0f) < 0.001f &&
                  stats.vertices == stats.triangles * 3 && origin != cap.end() && origin->ny == 1.0f &&
                  origin->palette == 5.0f && std::abs(origin->u - expected_origin_texel.u) < 0.001f &&
                  std::abs(origin->v - expected_origin_texel.v) < 0.001f && std::abs(origin->shade - 0.75f) < 0.001f &&
                  cap.size() >= 6 && cap[0].u != cap[2].u && cap[0].v != cap[1].v,
              "voxel support caps preserve the full flipped texture, upward normals, palette, shade, and exact area");

        support.source_projected = true;
        std::vector<Vertex> projected_cap;
        const TerrainSupportGeometryStats projected_stats =
            append_terrain_support_cap(projected_cap, support, support_art, support_shading);
        check(projected_stats.vertices == stats.vertices &&
                  std::ranges::all_of(projected_cap, [](const Vertex& vertex) { return vertex.z >= 2.0f; }) &&
                  std::ranges::any_of(projected_cap,
                                      [](const Vertex& vertex) { return vertex.z == 2.0f && vertex.palette == 5.0f; }),
              "a source-projected cap samples source cell zero but emits at world Z source+level");

        TerrainLayout local_art_layout;
        // Loaded through a fixture below; the direct cap test's support is reused after loading so
        // local cliff lookup exercises the shipping classifier instead of a duplicate test rule.
        std::array<std::uint8_t, kRoomW * kRoomH> local_tiles{};
        std::array<CellArt, kRoomW * kRoomH> local_art{};
        local_tiles[7]      = 0x52;
        local_art[7].sub[0] = {.tile = 29, .palette = 3};
        std::vector<Vertex> local_wall;
        TerrainLayoutLibrary local_art_library;
        std::string local_art_error;
        check(local_art_library.load("tests/fixtures/terrain_split_topology", local_art_error),
              std::format("local cliff-art topology loads: {}", local_art_error));
        const TerrainLayout* local_layout = local_art_library.find(0, 0, 0);
        const TerrainSupportSkirtStats local_stats =
            local_layout ? append_terrain_support_skirts(local_wall, *local_layout, local_tiles, local_art, 0.9f)
                         : TerrainSupportSkirtStats{};
        check(local_layout != nullptr && local_stats.local_wall_art == 1 && local_stats.missing_wall_art == 0 &&
                  !local_wall.empty(),
              "a support whose named wall tile is absent uses the room's nearest real cliff art");

        std::vector<Vertex> diagonal_wall;
        const std::array<CellArt, 1> wall_art = {support_art[0]};
        const TerrainWallStats wall_stats =
            append_terrain_wall(diagonal_wall, {0.0f, 0.0f}, {1.0f, 1.0f}, 0.0f, 1.0f, wall_art, 1, 1, 0.94f);
        const auto on_voxel_grid = [](float value) {
            return std::abs(value * static_cast<float>(kTerrainVoxelsPerCell) -
                            std::round(value * static_cast<float>(kTerrainVoxelsPerCell))) < 0.001f;
        };
        // A unit diagonal maps a 16x16-pixel metatile onto the true edge plane: the patch splitter
        // emits one quad per 8x8 tile region (2x2 here), every vertex lying on the authored edge
        // (x == z) rather than on an axis-aligned voxel staircase, with the edge's perpendicular
        // normal. Fractional edges keep sub-voxel positions, covered by the closure test below.
        check(wall_stats.faces == 2 * 2 && wall_stats.vertices == wall_stats.faces * 6 &&
                  diagonal_wall.size() == wall_stats.vertices &&
                  std::ranges::all_of(diagonal_wall,
                                      [&](const Vertex& vertex) {
                                          return std::abs(vertex.x - vertex.z) < 0.0001f && vertex.y >= 0.0f &&
                                                 vertex.y <= 1.0f;
                                      }) &&
                  std::ranges::any_of(
                      diagonal_wall,
                      [](const Vertex& vertex) { return vertex.y == 1.0f && std::abs(vertex.x) < 0.0001f; }) &&
                  std::ranges::any_of(
                      diagonal_wall,
                      [](const Vertex& vertex) { return vertex.y == 1.0f && std::abs(vertex.x - 1.0f) < 0.0001f; }) &&
                  std::ranges::all_of(diagonal_wall,
                                      [](const Vertex& vertex) {
                                          return vertex.ny == 0.0f && std::abs(vertex.nx + vertex.nz) < 0.001f &&
                                                 std::abs(vertex.nx) > 0.001f;
                                      }),
              "a diagonal contour lies on the authored edge plane with a true perpendicular normal");

        std::vector<Vertex> repeating_wall;
        const TerrainWallStats repeating_stats =
            append_repeating_terrain_wall(repeating_wall, {0.0f, 0.0f}, {1.25f, 0.0f}, 0.0f, 1.25f, wall_art[0], 0.94f);
        std::vector<Vertex> fractional_wall;
        const TerrainWallStats fractional_stats =
            append_repeating_terrain_wall(fractional_wall, {0.0f, 0.0f}, {0.3f, 0.0f}, 0.0f, 1.0f, wall_art[0], 0.94f);
        // Fixed density: one metatile per world cell along the wall. The 1.25-cell wall paints
        // round(1.25*16)=20 pixels: the patch starting at x=1.0 restarts the repeated metatile (its
        // left texels equal x=0's), x=0.5 lands in a different sub-tile, and a 0.3-cell wall keeps
        // its true 0.3 extent instead of snapping to the voxel grid. Both neighbours of a patch
        // boundary share the boundary position, so the restart is asserted by existence.
        const auto top_us = [&](const std::vector<Vertex>& wall, float x) {
            std::vector<float> values;
            for (const Vertex& vertex : wall) {
                if (vertex.y == 1.25f && std::abs(vertex.x - x) < 0.0001f && vertex.z == 0.0f)
                    values.push_back(vertex.u);
            }
            return values;
        };
        const std::vector<float> origin_us = top_us(repeating_wall, 0.0f);
        check(
            repeating_stats.faces == 3 * 3 && repeating_stats.vertices == 3 * 3 * 6 &&
                repeating_stats.texture_columns == 2 && repeating_stats.texture_rows == 2 && !origin_us.empty() &&
                origin_us[0] > 0.0f &&
                std::ranges::any_of(top_us(repeating_wall, 1.0f),
                                    [&](float u) { return std::abs(u - origin_us[0]) < 0.0001f; }) &&
                std::ranges::any_of(top_us(repeating_wall, 0.5f),
                                    [&](float u) { return std::abs(u - origin_us[0]) > 0.001f; }) &&
                fractional_stats.faces == 2 && fractional_stats.vertices > 0 &&
                std::ranges::any_of(fractional_wall,
                                    [](const Vertex& vertex) { return std::abs(vertex.x - 0.3f) < 0.0001f; }) &&
                !std::ranges::all_of(fractional_wall,
                                     [&](const Vertex& vertex) {
                                         return on_voxel_grid(vertex.x) && on_voxel_grid(vertex.y) &&
                                                on_voxel_grid(vertex.z);
                                     }),
            "fractional closures repeat one cliff metatile per cell at the true edge extent and clip without stretch");

        TerrainLayoutLibrary invalid_winding;
        std::string winding_error;
        check(!invalid_winding.load("tests/fixtures/terrain_invalid_winding", winding_error) &&
                  winding_error.contains("clockwise"),
              "terrain parsing rejects winding that would silently renumber facade edges");
        TerrainLayoutLibrary invalid_edge;
        std::string edge_error;
        check(!invalid_edge.load("tests/fixtures/terrain_invalid_edge", edge_error) &&
                  edge_error.contains("outside the support outline"),
              "terrain parsing rejects an out-of-range facade edge instead of modulo-wrapping it");
        TerrainLayoutLibrary invalid_open_edge;
        std::string open_edge_error;
        check(!invalid_open_edge.load("tests/fixtures/terrain_invalid_open_edge", open_edge_error) &&
                  open_edge_error.contains("room files cannot own support topology"),
              "terrain parsing rejects room-owned contour fragments before they can create false openings");

        TerrainLayoutLibrary split_sources;
        std::string split_error;
        check(split_sources.load("tests/fixtures/terrain_split_topology", "tests/fixtures/terrain_split_overlay",
                                 split_error),
              std::format("generated topology and committed overlays load from separate roots: {}", split_error));
        const TerrainLayout* split = split_sources.find(0, 0, 0);
        check(split != nullptr && split->support("generated") != nullptr && split->cell_level(0, 0) == 2.0f &&
                  !split->cell_level(1, 0),
              "a complete room overlay replaces generated levels, including explicit dot cells");

        TerrainLayoutLibrary generated_facades;
        std::string generated_facade_error;
        check(generated_facades.load("tests/fixtures/terrain_map_facades", generated_facade_error),
              std::format("map-derived FFA facade strips load with their support caps: {}", generated_facade_error));
        const TerrainLayout* generated = generated_facades.find(0, 0, 0);
        if (generated != nullptr) {
            std::vector<CellArt> generated_art(kRoomW * kRoomH);
            std::vector<Vertex> generated_vertices;
            const TerrainFacadeGeometryStats generated_stats =
                append_terrain_facades(generated_vertices, *generated, generated_art, 0.94f);
            const TerrainSupport* generated_support = generated->support("generated");
            check(generated_support && !generated_support->close_unfacaded_edges &&
                      generated->cell_level(0, 0) == 3.0f && generated->cell_level(2, 1) == 0.0f &&
                      !generated->cell_level(0, 1) && generated_stats.facades == 1 && generated_stats.segments == 1 &&
                      generated_stats.source_cells == 2,
                  "generated FFA levels and strips share one room view without assigning facade cells a cap");
        }

        TerrainLayoutLibrary invalid_map_facade;
        std::string invalid_map_facade_error;
        check(!invalid_map_facade.load("tests/fixtures/terrain_invalid_map_facade", invalid_map_facade_error) &&
                  invalid_map_facade_error.contains("overlap"),
              "map terrain rejects generated facade strips that assign one FFA source cell twice");

        TerrainLayoutLibrary invalid_map_levels;
        std::string invalid_map_levels_error;
        check(!invalid_map_levels.load("tests/fixtures/terrain_invalid_map_levels", invalid_map_levels_error) &&
                  invalid_map_levels_error.contains("all 8 rows"),
              "map terrain rejects a partial room-level authority before it can create a seam");
    }

    // ── 7. Long cliffs retain their authored multi-level topology and climb projection ──────────
    {
        TerrainLayoutLibrary terrain_library;
        std::string terrain_error;
        check(terrain_library.load("data/diorama/terrain", terrain_error),
              std::format("authored terrain layouts load: {}", terrain_error));
        const TerrainLayout* terrain = terrain_library.find(0x00, 7, 5);
        check(terrain != nullptr, "map $00 room (7,5) has authored long-cliff topology");
        const TerrainLayout* islands = terrain_library.find(0x00, 7, 4);
        check(islands != nullptr && islands->supports().size() == 3 && islands->facades().size() == 3 &&
                  islands->climbs().size() == 4,
              "room (7,4) owns three FFA-shaped platforms, three facade strips, and four vine links");
        if (islands != nullptr) {
            float area = 0.0f;
            for (const TerrainSupport& support : islands->supports()) area += support.area();
            check(std::abs(area - 20.0f) < 0.001f && islands->support_height_at(3.5f, 1.5f) == 6.0f &&
                      islands->support_height_at(2.5f, 5.5f) == 4.0f &&
                      islands->support_height_at(7.0f, 4.5f) == 5.0f && !islands->support_height_at(5.0f, 4.5f),
                  "room (7,4) keeps exactly 20 cells of disconnected authored platform area");
            check(islands->backdrop() && islands->backdrop()->z == 7.0f && islands->backdrop()->bottom == -1.0f &&
                      islands->backdrop()->top == 7.0f &&
                      std::ranges::none_of(islands->supports(), &TerrainSupport::close_unfacaded_edges),
                  "room (7,4) owns one source-projected cliff backdrop and refuses generic pillar closure");

            const std::array<std::uint8_t, kRoomW * kRoomH> island_tiles = {} /* taken out of the history: it was the ROM's */;
            std::vector<CellArt> island_art(kRoomW * kRoomH);
            std::vector<Vertex> island_vertices;
            const TerrainFacadeGeometryStats backdrop_stats =
                append_terrain_facades(island_vertices, *islands, island_art, 0.94f);
            const TerrainSupportSkirtStats island_skirts =
                append_terrain_support_skirts(island_vertices, *islands, island_tiles, island_art, 0.94f);
            check(backdrop_stats.backdrops == 1 && backdrop_stats.backdrop_cells == 50 && backdrop_stats.facades == 3 &&
                      backdrop_stats.segments == 60 && backdrop_stats.source_cells == 10 && island_skirts.edges == 0 &&
                      island_skirts.vertices == 0,
                  "the FFA cliff picture becomes 50 backdrop cells plus three short ledge lips, never support towers");
        }
        if (terrain != nullptr) {
            check(terrain->cell_level(0, 0) == 4.0f && terrain->cell_level(7, 2) == 3.0f &&
                      terrain->cell_level(0, 7) == 0.0f && terrain->cell_level(9, 7) == 1.0f &&
                      !terrain->cell_level(9, 0),
                  "the room retains distinct 0/1/3/4/5 terrain levels instead of one binary upper terrace");
            check(terrain->facades().size() == 5 && terrain->facades().front().source_rows == 3 &&
                      terrain->facades().front().bottom == 0.0f && terrain->facades().front().top == 4.0f,
                  "the three-row western source strip is one four-level facade, not three independent walls");
            const TerrainSupport* upper_west = terrain->support("upper-west");
            const TerrainSupport* upper_east = terrain->support("upper-east");
            const TerrainSupport* lower_east = terrain->support("lower-east");
            check(terrain->supports().size() == 4 && upper_west && upper_east && lower_east &&
                      std::abs(upper_west->area() - 8.0f) < 0.001f && std::abs(upper_east->area() - 6.0f) < 0.001f &&
                      std::abs(lower_east->area() - 13.0f) < 0.001f &&
                      std::ranges::none_of(terrain->supports(), &TerrainSupport::close_unfacaded_edges),
                  "the authored FFA supports retain their exact plan-view areas without becoming visual towers");
            check(upper_west && terrain_support_owns_cell(*upper_west, 0, 0) &&
                      !terrain_support_owns_cell(*upper_west, 9, 7),
                  "support replacement applies only to cells with positive polygon overlap");
            check(upper_west && upper_west->source_projected && upper_west->world_point({1.5f, 0.5f}).z == 4.5f,
                  "source-picture support coordinates unproject to world Z without changing art ownership");
            check(lower_east && lower_east->outline.size() == 11 && lower_east->outline[10].x == 7.0f &&
                      lower_east->outline[10].z == 4.0f && lower_east->outline[0].x == 6.0f &&
                      lower_east->outline[0].z == 5.0f && lower_east->outline[1].x == 7.0f &&
                      lower_east->outline[1].z == 6.0f,
                  "the room-clipped lower support retains both diagonal edges of the source V contour");
            check(terrain->support_height_at(7.5f, 2.0f) == 5.0f && terrain->support_height_at(7.5f, 2.25f) == 3.0f &&
                      !terrain->support_height_at(6.25f, 4.25f),
                  "support queries choose the highest shared edge and reject the V's bounding-box notch");
            const auto& lower_corner = terrain->facades().back();
            check(lower_corner.support_name == "lower-east" && lower_corner.support_first_edge == 8 &&
                      lower_corner.support_vertices == std::vector<int>({8, 10, 0, 1, 3}) &&
                      lower_corner.path.size() == 5 && lower_corner.path[0].x == 7.0f &&
                      lower_corner.path[0].z == 5.0f && lower_corner.path[1].x == 7.0f &&
                      lower_corner.path[1].z == 7.0f && lower_corner.path[2].x == 6.0f &&
                      lower_corner.path[2].z == 8.0f,
                  "facade art derives its turning wall top directly from the lower support V");
            check(terrain->climbs().size() == 5, "all five authored room (7,5) climb links are retained");

            const auto midpoint = terrain->project_climb(2.5f, 1.5f);
            check(midpoint && midpoint->climbing && std::abs(midpoint->x - 2.5f) < 0.001f &&
                      std::abs(midpoint->y - 2.0f) < 0.001f && std::abs(midpoint->z - 2.5f) < 0.001f,
                  "guest movement through the long vine maps vertically at its fixed world cliff plane");

            const std::array<std::uint8_t, kRoomW * kRoomH> tiles = {} /* taken out of the history: it was the ROM's */;
            const RoomScene pattern = synthesize_room_scene(0x00, 7, 5, tiles);
            std::vector<Metatile> metatiles(0x65);
            metatiles[0x0b].attr_b = 0x08;
            std::vector<CellArt> art(kRoomW * kRoomH);
            for (std::size_t cell = 0; cell < art.size(); ++cell) {
                for (std::size_t quadrant = 0; quadrant < art[cell].sub.size(); ++quadrant) {
                    art[cell].sub[quadrant].tile    = static_cast<std::uint16_t>((cell * 4 + quadrant) % 512);
                    art[cell].sub[quadrant].palette = static_cast<std::uint8_t>((cell + quadrant) % 8);
                }
            }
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
            check(std::abs(old_binary.walk_height_at(0.25f, 0.25f)) < 0.001f &&
                      std::abs(authored.walk_height_at(0.25f, 0.25f)) < 0.001f &&
                      std::abs(authored.walk_height_at(1.5f, 0.5f) - 4.0f) < 0.001f,
                  "an isolated room never infers elevation while the explicit diagnostic retains level four");
            check(std::abs(authored.walk_height_at(6.25f, 4.25f)) < 0.001f &&
                      std::abs(authored.walk_height_at(6.875f, 4.25f) - 3.0f) < 0.001f,
                  "walk height follows both sides of the V contour instead of its rectangular cell footprint");
            check(std::abs(authored.walk_height_at(7.5f, 2.0f) - 5.0f) < 0.001f,
                  "runtime walk queries choose the highest support on an exact shared edge");
            check(authored.terrain_supports == 4 && authored.terrain_support_triangles > 0 &&
                      authored.terrain_support_vertices == authored.terrain_support_triangles * 3 &&
                      std::abs(authored.terrain_support_projected_area - 29.0f) < 0.001f,
                  "rendered caps tessellate the same four supports without gaining bounding-box area");
            check(authored.terrain_support_skirt_edges == 0 && authored.terrain_support_skirt_vertices == 0,
                  std::format("authored FFA facade strips own the room walls without generic closure "
                              "({} edges, {} vertices)",
                              authored.terrain_support_skirt_edges, authored.terrain_support_skirt_vertices));
            std::vector<Vertex> skirt_vertices;
            const TerrainSupportSkirtStats skirt_stats =
                append_terrain_support_skirts(skirt_vertices, *terrain, tiles, art, 0.94f);
            check(skirt_stats.edges == 0 && skirt_stats.vertices == 0 && skirt_stats.missing_wall_art == 0,
                  std::format("room-level facade ownership suppresses every unpainted collision edge "
                              "({} edges, {} vertices)",
                              skirt_stats.edges, skirt_stats.vertices));

            check(authored.terrain_facades == 5 && authored.terrain_facade_segments == 14 &&
                      authored.terrain_facade_source_cells == 39 && authored.terrain_facade_vertices == 936,
                  std::format("the terrain mesh consumes all 39 source cells once across five support-derived "
                              "arcs ({} vertices)",
                              authored.terrain_facade_vertices));
            check(authored.terrain_diagonal_facade_segments == 7,
                  "the authored mesh retains every diagonal segment in its support-derived facade arcs");

            const bool player_on_vine = actor_is_on_vine(40, 24, tiles, metatiles);
            const ActorSprite player  = {.foot_x = 40, .foot_y = 24, .player = true, .on_vine = player_on_vine};
            const SpriteBatch sprites = build_actor_sprite_batch(std::span(&player, 1), false, &authored);
            check(sprites.player_found && std::abs(sprites.player_x - 2.5f) < 0.001f &&
                      std::abs(sprites.player_y - 2.0f) < 0.001f && std::abs(sprites.player_z - 2.5f) < 0.001f &&
                      !sprites.vertices.empty() && std::abs(sprites.vertices.front().y - 2.0f) < 0.001f &&
                      std::abs(sprites.vertices.front().z - 2.5f) < 0.001f,
                  "a vine-positive actor and the player camera anchor consume the same climb projection");

            const bool enemy_on_vine       = actor_is_on_vine(120, 49, tiles, metatiles);
            const ActorSprite enemy        = {.slot = 8, .foot_x = 120, .foot_y = 49, .on_vine = enemy_on_vine};
            const SpriteBatch enemy_sprite = build_actor_sprite_batch(std::span(&enemy, 1), false, &authored);
            check(!enemy_on_vine && !enemy_sprite.vertices.empty() &&
                      std::abs(enemy_sprite.vertices.front().x - 7.5f) < 0.001f &&
                      std::abs(enemy_sprite.vertices.front().y - 3.0f) < 0.001f &&
                      std::abs(enemy_sprite.vertices.front().z - 6.0625f) < 0.001f,
                  "the real slot-8 baseline stands on level three instead of snapping onto an overlapping vine");

            const TerrainLayout* contour_room   = terrain_library.find(0x00, 7, 6);
            const TerrainLayout* east_room      = terrain_library.find(0x00, 8, 5);
            const TerrainLayout* southeast_room = terrain_library.find(0x00, 8, 6);
            const TerrainLayout* west_room      = terrain_library.find(0x00, 6, 6);
            check(contour_room != nullptr && east_room != nullptr && southeast_room != nullptr &&
                      west_room != nullptr && terrain_library.layout_count() == 6,
                  "map-space contours generate all room views touched by their connected geometry");
            if (contour_room != nullptr) {
                const TerrainSupport* northwest = contour_room->support("northwest-contour");
                const TerrainSupport* southeast = contour_room->support("southeast");
                check(northwest && southeast && std::abs(northwest->area() - 5.5f) < 0.001f &&
                          std::abs(southeast->area() - 2.0f) < 0.001f && contour_room->climbs().empty() &&
                          !northwest->close_unfacaded_edges && !southeast->close_unfacaded_edges,
                      "room (7,6) retains both exact level-one collision loops without inventing walls or a climb");
                check(contour_room->support_height_at(1.1f, 2.75f) == 1.0f &&
                          !contour_room->support_height_at(1.5f, 2.75f) &&
                          contour_room->support_height_at(9.5f, 1.0f) == 1.0f,
                      "walk support follows both sides of the northwest diagonal and the northeast shelf");

                const std::array<std::uint8_t, kRoomW * kRoomH> contour_tiles = {} /* taken out of the history: it was the ROM's */;
                const RoomScene contour_pattern = synthesize_room_scene(0x00, 7, 6, contour_tiles);
                const RoomMesh contour_mesh =
                    build_room_mesh(contour_tiles, metatiles, art, nullptr, 0x00, {}, 0.0f, &terrain_models,
                                    terrain_palettes, &contour_pattern, contour_room);
                check(contour_mesh.terrain_supports == 2 &&
                          std::abs(contour_mesh.terrain_support_projected_area - 7.5f) < 0.001f &&
                          contour_mesh.terrain_facades == 3 && contour_mesh.terrain_facade_segments == 4 &&
                          contour_mesh.terrain_diagonal_facade_segments == 1,
                      "room (7,6) cap and facade geometry consume the same two closed contours");
                check(contour_mesh.terrain_support_skirt_edges == 0 && contour_mesh.terrain_support_skirt_vertices == 0,
                      "the room's three source strips own its walls without generic north/south closures");
            }

            if (east_room != nullptr && southeast_room != nullptr && west_room != nullptr && contour_room != nullptr) {
                const TerrainSupport* east_lower       = east_room->support("lower-east");
                const TerrainSupport* room75_southeast = terrain->support("southeast");
                const TerrainSupport* east_southeast   = east_room->support("southeast");
                const TerrainSupport* south_southeast  = contour_room->support("southeast");
                const TerrainSupport* far_southeast    = southeast_room->support("southeast");
                const TerrainSupport* west_northwest   = west_room->support("northwest-contour");
                const TerrainSupport* south_northwest  = contour_room->support("northwest-contour");
                check(lower_east && east_lower && lower_east->edge_is_open(4) && east_lower->edge_is_open(12) &&
                          lower_east->outline[4].x == 10.0f && east_lower->outline[12].x == 0.0f &&
                          !lower_east->close_unfacaded_edges && east_lower->close_unfacaded_edges &&
                          std::abs(lower_east->area() + east_lower->area() - 29.0f) < 0.001f,
                      "the level-three contour conserves area while only its FFA-authored room suppresses skirts");
                check(room75_southeast && east_southeast && south_southeast && far_southeast &&
                          room75_southeast->edge_is_open(0) && room75_southeast->edge_is_open(4) &&
                          std::abs(room75_southeast->area() + east_southeast->area() + south_southeast->area() +
                                   far_southeast->area() - 9.5f) < 0.001f,
                      "the southeast cliff remains one contour while clipped across four room views");
                check(west_northwest && south_northwest && west_northwest->edge_is_open(11) &&
                          south_northwest->edge_is_open(1) &&
                          std::abs(west_northwest->area() + south_northwest->area() - 14.5f) < 0.001f,
                      "the northwest cliff continues west with reversed matching seam edges and conserved area");
            }
        }
    }

    // ── N. Map-space climbs distribute into every room view they touch ──────────────────────────
    {
        TerrainLayoutLibrary map_climbs;
        std::string climbs_error;
        check(map_climbs.load("tests/fixtures/terrain_map_climbs", climbs_error),
              std::format("map topology with map-space climbs loads: {}", climbs_error));
        const TerrainLayout* west = map_climbs.find(0, 0, 0);
        const TerrainLayout* east = map_climbs.find(0, 1, 0);
        check(west != nullptr && east != nullptr && west->climbs().size() == 1 && east->climbs().size() == 1,
              "a map-space climb crossing a room seam lands in both room views");
        if (west != nullptr && east != nullptr) {
            const TerrainClimb& w = west->climbs().front();
            const TerrainClimb& e = east->climbs().front();
            check(std::abs(w.guest_x0 - 9.5f) < 0.001f && std::abs(w.guest_x1 - 10.5f) < 0.001f &&
                      std::abs(w.guest_z0 - 4.0f) < 0.001f && w.bottom == 0.0f && w.top == 2.0f,
                  "the west room view keeps the climb in its own guest coordinates");
            check(std::abs(e.guest_x0 + 0.5f) < 0.001f && std::abs(e.guest_x1 - 0.5f) < 0.001f &&
                      std::abs(e.world_x1 - 0.5f) < 0.001f && e.top == 2.0f,
                  "the east room view receives the same climb translated by the room origin");
            const auto west_mid = west->project_climb(10.0f, 4.0f);
            const auto east_mid = east->project_climb(0.0f, 4.0f);
            check(west_mid && east_mid && west_mid->climbing && east_mid->climbing &&
                      std::abs(west_mid->y - 1.0f) < 0.001f && std::abs(east_mid->y - 1.0f) < 0.001f,
                  "climb projection works from either side of the seam at the shared midpoint");
        }
        check(map_climbs.find(0, 0, 1) == nullptr, "a room the climb and support never touch gains no layout view");
    }

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
