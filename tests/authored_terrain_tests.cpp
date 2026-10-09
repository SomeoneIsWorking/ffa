#include <algorithm>
#include <cmath>
#include <filesystem>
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
} // namespace

int main() {
    using namespace ffa::world;

    // ── 1. The checked-in map-$00 terrain is AoM's, and its long cliffs keep their topology ─────
    {
        TerrainLayoutLibrary terrain_library;
        std::string terrain_error;
        check(terrain_library.load("data/diorama/terrain", terrain_error),
              std::format("authored terrain layouts load: {}", terrain_error));
        const auto drafted_views = [&](int map, int width, int height) {
            int drafted = 0;
            for (int room_y = 0; room_y < height; ++room_y) {
                for (int room_x = 0; room_x < width; ++room_x) {
                    const TerrainLayout* view = terrain_library.find(map, room_x, room_y);
                    drafted += view != nullptr && view->supports().empty() && view->facades().empty() &&
                               !view->backdrop() && view->owns_all_cell_levels();
                }
            }
            return drafted;
        };
        int room_files = 0;
        for (const auto& entry : std::filesystem::directory_iterator("data/diorama/terrain")) {
            room_files += entry.path().extension() == ".terrain";
        }
        int drafted = 0;
        for (int map = 0; map < 16; ++map) { drafted += drafted_views(map, 16, 16); }
        check(room_files > 0 && terrain_library.layout_count() == room_files && drafted == room_files,
              std::format("every one of the {} authored room files loads as a complete AoM draft without supports, "
                          "facades or backdrops ({} layouts, {} drafted views)",
                          room_files, terrain_library.layout_count(), drafted));
        const TerrainLayout* start_room = terrain_library.find(0x00, 7, 5);
        check(start_room != nullptr && start_room->cell_level(0, 0) == 4.0f && start_room->cell_level(5, 0) == 5.0f &&
                  start_room->cell_level(7, 4) == 3.0f && start_room->cell_level(0, 2) == 0.0f &&
                  start_room->cell_level(0, 5) == -0.5f && start_room->climbs().size() == 3,
              "room (7,5) is AoM's 4/5 terraces, level-3 plateau and river with its three vine channels");
        const TerrainLayout* drafted_cliff = terrain_library.find(0x00, 7, 4);
        check(drafted_cliff != nullptr && drafted_cliff->supports().empty() && drafted_cliff->facades().empty() &&
                  !drafted_cliff->backdrop() && drafted_cliff->climbs().empty() &&
                  drafted_cliff->cell_level(0, 0) == 11.0f && drafted_cliff->cell_level(3, 7) == 6.0f &&
                  drafted_cliff->cell_level(9, 0) == 10.5f,
              "room (7,4) is AoM's cliff at 11 with its level-6 shelf, without supports, facades or climbs");
        TerrainLayoutLibrary backdrop_library;
        std::string backdrop_error;
        check(backdrop_library.load("tests/fixtures/terrain_cliff_backdrop", backdrop_error),
              std::format("cliff backdrop fixture loads: {}", backdrop_error));
        const TerrainLayout* islands = backdrop_library.find(0x00, 7, 4);
        check(islands != nullptr && islands->supports().size() == 3 && islands->facades().size() == 3 &&
                  islands->climbs().size() == 4,
              "the backdrop fixture owns three platforms, three facade strips, and four vine links");
        if (islands != nullptr) {
            float area = 0.0f;
            for (const TerrainSupport& support : islands->supports()) area += support.area();
            check(std::abs(area - 20.0f) < 0.001f && islands->support_height_at(3.5f, 1.5f) == 6.0f &&
                      islands->support_height_at(2.5f, 5.5f) == 4.0f &&
                      islands->support_height_at(7.0f, 4.5f) == 5.0f && !islands->support_height_at(5.0f, 4.5f),
                  "the backdrop fixture keeps exactly 20 cells of disconnected authored platform area");
            check(islands->backdrop() && islands->backdrop()->z == 7.0f && islands->backdrop()->bottom == -1.0f &&
                      islands->backdrop()->top == 7.0f &&
                      std::ranges::none_of(islands->supports(), &TerrainSupport::close_unfacaded_edges),
                  "the backdrop fixture owns one source-projected cliff backdrop and refuses generic pillar closure");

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
        const TerrainLayout* slab_room  = terrain_library.find(0x00, 6, 4);
        const TerrainLayout* shelf_room = terrain_library.find(0x00, 8, 4);
        const TerrainLayout* tower_room = terrain_library.find(0x00, 6, 5);
        check(slab_room != nullptr && shelf_room != nullptr && tower_room != nullptr &&
                  slab_room->cell_level(0, 0) == 11.0f && shelf_room->cell_level(0, 0) == 7.0f &&
                  shelf_room->cell_level(2, 0) == 6.0f && tower_room->cell_level(1, 0) == 11.0f &&
                  tower_room->cell_level(9, 7) == 0.0f && tower_room->climbs().empty(),
              "neighbor views keep AoM's quantized levels; the tower's vine has no walkable top, so no climb");

        // FFA-staged rooms (6,5) (6,6) (7,5) (7,6) (8,5) (8,6) and their supports, kept as a fixture.
        TerrainLayoutLibrary staged_library;
        std::string staged_error;
        check(staged_library.load("tests/fixtures/terrain_long_cliff", staged_error),
              std::format("long-cliff fixture loads: {}", staged_error));
        const TerrainLayout* terrain = staged_library.find(0x00, 7, 5);
        check(terrain != nullptr, "the fixture's room (7,5) has authored long-cliff topology");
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
                      authored.terrain_facade_source_cells == 39 && authored.terrain_facade_vertices == 92160,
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

            const TerrainLayout* contour_room   = staged_library.find(0x00, 7, 6);
            const TerrainLayout* east_room      = staged_library.find(0x00, 8, 5);
            const TerrainLayout* southeast_room = staged_library.find(0x00, 8, 6);
            const TerrainLayout* west_room      = staged_library.find(0x00, 6, 6);
            const TerrainLayout* staged_tower   = staged_library.find(0x00, 6, 5);
            check(contour_room != nullptr && east_room != nullptr && southeast_room != nullptr &&
                      west_room != nullptr && staged_tower != nullptr && staged_library.layout_count() == 6,
                  "the long-cliff fixture loads its six connected hand-authored views");
            if (staged_tower != nullptr) {
                check(staged_tower->facades().size() == 23 && staged_tower->climbs().size() == 1 &&
                          staged_tower->cell_level(0, 0) == 11.0f && staged_tower->cell_level(9, 7) == 0.0f,
                      "the staged tower retains its boundary and step facades and its east climb");
            }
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

    // ── 2. Map-space climbs distribute into every room view they touch ──────────────────────────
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
