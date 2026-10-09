#include <algorithm>
#include <cmath>
#include <format>
#include <print>
#include <string_view>
#include <utility>
#include <vector>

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
              "a continuous cliff ribbon replaces one ground quad without redundant seam geometry");
        const auto cliff_vertex = [&](const Vertex& vertex) {
            return std::abs(vertex.ny) < 0.001f && std::abs(std::abs(vertex.nz) - 1.0f) < 0.001f && vertex.x <= 1.0f &&
                   std::abs(vertex.z - 2.0f) < 0.001f;
        };
        check(std::ranges::count_if(mesh.vertices, cliff_vertex) >= 4 * 6 &&
                  std::ranges::any_of(
                      mesh.vertices,
                      [&](const Vertex& vertex) { return cliff_vertex(vertex) && std::abs(vertex.y) < 0.001f; }) &&
                  std::ranges::any_of(
                      mesh.vertices,
                      [&](const Vertex& vertex) { return cliff_vertex(vertex) && std::abs(vertex.y - 1.0f) < 0.001f; }),
              "the cliff's complete source picture unprojects to one vertical face submitted to the shadow pass");
        check(!mesh.model_vertices.empty(), "model vertices are generated from synthesized pattern scene");
        check(std::ranges::all_of(mesh.model_vertices, [](const ModelVertex& vertex) { return vertex.z >= 1.0f; }) &&
                  std::ranges::any_of(mesh.model_vertices, [](const ModelVertex& vertex) { return vertex.z > 2.0f; }),
              "tree and same-cell prop geometry follow their projected plateau and cliff surfaces");
        const TerrainPoint upper_actor = mesh.project_guest(0.5f, 0.5f, false);
        const TerrainPoint cliff_actor = mesh.project_guest(0.5f, 1.5f, false);
        check(upper_actor.y == 1.0f && upper_actor.z == 1.5f && cliff_actor.y == 0.5f && cliff_actor.z == 2.0f,
              std::format("game actors use the same source-to-world projection as plateau and cliff geometry "
                          "(upper y={} z={}, cliff y={} z={})",
                          upper_actor.y, upper_actor.z, cliff_actor.y, cliff_actor.z));
    }

    // ── 6. Support tessellation preserves the live art contract ────────────────────────────────
    {
        CliffSurfaceCell torn_surface{
            .heights               = {1.0f, 1.0f, 1.0f, 1.0f},
            .source_projected      = true,
            .east_neighbor_heights = {0.0f, 0.0f},
            .close_east            = true,
        };
        std::vector<Vertex> closed_surface;
        TerrainShadeGrid seam_shading;
        seam_shading.fill(1.0f);
        append_cell_surface(closed_surface, 0, 0, torn_surface, CellArt{}, seam_shading);
        check(closed_surface.size() > 4 * 6,
              "a projected profile discontinuity emits one owned textured seam instead of a clear hole");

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
                  cap.size() >= 6 &&
                  std::ranges::all_of(cap,
                                      [](const Vertex& vertex) {
                                          return vertex.u >= 0.0f && vertex.u <= 1.0f && vertex.v >= 0.0f &&
                                                 vertex.v <= 1.0f;
                                      }),
              "voxel support caps preserve the source texels, upward normals, palette, shade, and exact area");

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
            return std::abs(value * static_cast<float>(kVoxelsPerCell) -
                            std::round(value * static_cast<float>(kVoxelsPerCell))) < 0.001f;
        };
        // A unit diagonal maps to one vertical face per 1/16 path voxel and per 1/16 height voxel.
        // The contour is therefore a stepped, axis-aligned surface: every coordinate is on the
        // shared lattice and the normal follows the dominant contour axis.
        check(wall_stats.faces == 16 * 16 && wall_stats.vertices == wall_stats.faces * 6 &&
                  diagonal_wall.size() == wall_stats.vertices &&
                  std::ranges::all_of(diagonal_wall,
                                      [&](const Vertex& vertex) {
                                          return on_voxel_grid(vertex.x) && on_voxel_grid(vertex.y) &&
                                                 on_voxel_grid(vertex.z) && vertex.y >= 0.0f && vertex.y <= 1.0f;
                                      }) &&
                  std::ranges::all_of(diagonal_wall,
                                      [](const Vertex& vertex) {
                                          return vertex.ny == 0.0f &&
                                                 ((std::abs(vertex.nz) == 1.0f && vertex.nx == 0.0f) ||
                                                  (std::abs(vertex.nx) == 1.0f && vertex.nz == 0.0f));
                                      }),
              "a diagonal contour becomes axis-aligned faces on the shared voxel lattice");

        std::vector<Vertex> repeating_wall;
        const TerrainWallStats repeating_stats =
            append_repeating_terrain_wall(repeating_wall, {0.0f, 0.0f}, {1.25f, 0.0f}, 0.0f, 1.25f, wall_art[0], 0.94f);
        std::vector<Vertex> fractional_wall;
        const TerrainWallStats fractional_stats =
            append_repeating_terrain_wall(fractional_wall, {0.0f, 0.0f}, {0.3f, 0.0f}, 0.0f, 1.0f, wall_art[0], 0.94f);
        // Fixed density: one metatile per world cell along the wall. The 1.25-cell wall paints
        // 20 path voxels and 20 height voxels: the face at x=1.0 restarts the repeated metatile
        // (its left texel equals x=0's), while x=0.5 lands in a different sub-tile. A fractional
        // wall is quantized to the same 1/16 lattice rather than creating sub-voxel coordinates.
        const auto top_us = [&](const std::vector<Vertex>& wall, float x) {
            std::vector<float> values;
            for (const Vertex& vertex : wall) {
                if (vertex.y == 1.25f && std::abs(vertex.x - x) < 0.0001f && vertex.z == 0.0f)
                    values.push_back(vertex.u);
            }
            return values;
        };
        const std::vector<float> origin_us = top_us(repeating_wall, 0.0f);
        check(repeating_stats.faces == 20 * 20 && repeating_stats.vertices == 20 * 20 * 6 &&
                  repeating_stats.texture_columns == 2 && repeating_stats.texture_rows == 2 && !origin_us.empty() &&
                  origin_us[0] > 0.0f &&
                  std::ranges::any_of(top_us(repeating_wall, 1.0f),
                                      [&](float u) { return std::abs(u - origin_us[0]) < 0.0001f; }) &&
                  std::ranges::any_of(top_us(repeating_wall, 0.5f),
                                      [&](float u) { return std::abs(u - origin_us[0]) > 0.001f; }) &&
                  fractional_stats.faces == 5 * 16 && fractional_stats.vertices == 5 * 16 * 6 &&
                  std::ranges::any_of(fractional_wall,
                                      [](const Vertex& vertex) { return std::abs(vertex.x - 0.3125f) < 0.0001f; }) &&
                  std::ranges::all_of(fractional_wall,
                                      [&](const Vertex& vertex) {
                                          return on_voxel_grid(vertex.x) && on_voxel_grid(vertex.y) &&
                                                 on_voxel_grid(vertex.z);
                                      }),
              "fractional closures repeat one cliff metatile per cell and stay on the shared voxel lattice");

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

        TerrainLayoutLibrary no_map;
        std::string no_map_error;
        const TerrainLayout* unsupported =
            no_map.load("tests/fixtures/terrain_no_map", no_map_error) ? no_map.find(0, 0, 0) : nullptr;
        check(unsupported != nullptr && unsupported->supports().empty() && unsupported->cell_level(0, 0) == 1.0f,
              std::format("a map without a map file loads its rooms with no supports: {}", no_map_error));
        TerrainLayoutLibrary empty_map;
        std::string empty_map_error;
        check(!empty_map.load("tests/fixtures/terrain_invalid_empty_map", empty_map_error) &&
                  empty_map_error.contains("a map without map-space terrain has no map file"),
              "a map file without records is refused and names the absent-file rule");
    }

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
