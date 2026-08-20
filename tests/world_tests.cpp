// World tests: the C++ ROM reader must agree with the Python pipeline that is verified against the
// running game, and the mesh builder must not silently invent geometry.

#include <format>
#include <print>
#include <set>
#include <string>
#include <utility>
#include <vector>

#include "world/collision.h"
#include "world/diorama_mesh.h"
#include "world/rom_data.h"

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
    // Without a ROM there is nothing to compare against, and that must be stated rather than
    // passing vacuously.
    ffa::world::RomData rom;
    std::string err;
    check(!rom.load({}, err), "an empty image is rejected");
    check(!rom.loaded(), "a failed load leaves the object unusable");
    check(rom.metatiles(0).empty(), "metatiles() is empty when nothing loaded");

    // With NO authored placements every cell lies FLAT and is reported as unauthored. Flat is the
    // only fallback that invents nothing; a room that silently guessed things into standing would
    // look finished while being a guess.
    std::vector<std::uint8_t> tiles(ffa::world::kRoomW * ffa::world::kRoomH, 0);
    std::vector<ffa::world::Metatile> mts(1);
    mts[0].attr_a   = 0x00; // blocks land, water and air
    mts[0].attr_b   = 0x00;
    const auto bare = ffa::world::build_room_mesh(tiles, mts, {}, nullptr, 0);
    check(!bare.vertices.empty(), "a full room produces geometry");
    check(bare.unauthored_cells == ffa::world::kRoomW * ffa::world::kRoomH,
          "with no authored table every cell is reported as UNAUTHORED");
    check(bare.authored_cells == 0, "nothing is claimed as authored when no table was given");
    check(bare.standing_objects == 0, "nothing stands up without being authored to");
    check(bare.cells[0].spec.shape == ffa::world::Shape::kFlat,
          "an unauthored cell lies flat rather than being guessed into a box");
    check(bare.cells[0].rom_class == ffa::world::RomClass::kBlocksLandAndAir,
          "the ROM's own class is still reported, even though it does not decide the drawing");

    // Shipping placement is per room and per cell. A loaded room scene is authoritative: a
    // missing cell does not fall through to the old map-wide metatile classifier.
    {
        ffa::world::RoomSceneLibrary rooms;
        check(rooms.load("data/diorama/rooms", err), "the committed manual room scenes load");
        check(rooms.scene_count() == 2 && rooms.placement_count() == 85,
              "both manual rooms and every explicit cell are counted");
        const auto* cliff = rooms.find(0x00, 0x05, 0x06);
        check(cliff != nullptr, "the outdoor cliff room is keyed by its exact map and room coordinates");
        const auto* upper_tree = cliff ? cliff->find(0, 0, 0x37) : nullptr;
        check(upper_tree && upper_tree->spec.shape == ffa::world::Shape::kModel && upper_tree->spec.level == 1.0f,
              "the northwest tree is explicitly modelled on the upper terrace");
        const auto* bend_tree = cliff ? cliff->find(0, 3, 0x37) : nullptr;
        check(bend_tree && bend_tree->spec.edge_metatile == 0x51 &&
                  (bend_tree->spec.extra_edges & ffa::world::ShapeSpec::kEastEdge) != 0,
              "the terrace bend explicitly names its cliff-art side closure");
        check(cliff && cliff->find(0, 0, 0x36) == nullptr,
              "a room placement refuses a cell whose expected metatile no longer matches");
        check(cliff && cliff->find(2, 2, 0x69) == nullptr,
              "an omitted cell stays unplaced instead of inheriting a tile-wide rule");

        ffa::world::ShapeTable legacy;
        check(legacy.load_text("00 $00 upright\n", "<legacy>", err), "the legacy rule used by the falsifier parses");
        const auto manual = ffa::world::build_room_mesh(tiles, mts, {}, &legacy, 0, {}, 0.0f, nullptr, {}, cliff);
        check(manual.cells[0].spec.shape == ffa::world::Shape::kFlat,
              "a manual room never falls through to a map-wide tile classifier");
    }

    // `face=camera` is not a synonym for the historical +z plane. Its mesh must retain the
    // horizontal offset that the terrain shader rotates into the current camera basis; otherwise
    // an indoor flame is a thin edge as soon as the player turns the room camera.
    {
        ffa::world::ShapeTable table;
        check(table.load_text("00 $00 upright face=camera\n", "<camera-facing>", err),
              "a camera-facing upright placement parses");
        const auto mesh = ffa::world::build_room_mesh(tiles, mts, {}, &table, 0);
        bool tagged = false, has_left = false, has_right = false;
        for (const auto& v : mesh.vertices) {
            if (v.billboard_enabled < 0.5f) continue;
            tagged = true;
            has_left |= v.billboard_offset < -0.1f;
            has_right |= v.billboard_offset > 0.1f;
        }
        check(tagged && has_left && has_right,
              "a camera-facing upright carries signed offsets for shader-time rotation");
    }

    mts[0].attr_b = 0x04; // kMaskAir: blocks land but a flying object passes over
    check(ffa::world::build_room_mesh(tiles, mts, {}, nullptr, 0).cells[0].rom_class ==
              ffa::world::RomClass::kBlocksLandOnly,
          "a cell that blocks land but not air is reported as furniture-like");
    mts[0].attr_a = 0x30; // land-passable
    check(ffa::world::build_room_mesh(tiles, mts, {}, nullptr, 0).cells[0].rom_class == ffa::world::RomClass::kWalkable,
          "a land-passable cell is reported as walkable");

    // A short room must not produce a partial mesh.
    std::vector<std::uint8_t> shortRoom(10, 0);
    check(ffa::world::build_room_mesh(shortRoom, mts, {}, nullptr, 0).vertices.empty(),
          "an undersized room yields no mesh rather than a partial one");

    // ── the authored shape table ────────────────────────────────────────────────────────────────
    // The parser must ACCEPT what the format promises and REJECT what it does not. A parser only
    // tested on good input is one that silently drops every typo.
    {
        using namespace ffa::world;
        int map = 0, mt = 0;
        ShapeSpec spec;
        std::string error;

        check(parse_shape_line("0d $2c upright h=0.6 face=x+ group=rock # boulder", 1, map, mt, spec, error),
              "a well-formed authored line parses");
        check(map == 0x0d && mt == 0x2c, "the map and metatile are read as hex");
        check(spec.shape == Shape::kUpright, "the placement name is read");
        check(spec.height == 0.6f, "the tuning keys are read");
        check(spec.facing == Facing::kXPlus, "face=x+ is read");
        check(spec.group == "rock", "the group is read");
        check(spec.note == "boulder", "the authoring note is kept, not discarded");
        check(parse_shape_line("00 $51 upright face=z+ edge=east edge-art=$51 level=1", 2, map, mt, spec, error) &&
                  spec.facing == Facing::kZPlus && spec.level == 1.0f && spec.edge_metatile == 0x51 &&
                  (spec.extra_edges & ShapeSpec::kEastEdge) != 0,
              "a fixed cliff front, explicit side closure and exact ground level parse together");
        check(parse_shape_line("* $52 flat", 2, map, mt, spec, error) && map == -1, "'*' means every map");
        check(parse_shape_line("  # just a comment", 3, map, mt, spec, error) && mt == -1,
              "a comment line yields no entry and is not an error");
        check(parse_shape_line("", 4, map, mt, spec, error) && mt == -1,
              "a blank line yields no entry and is not an error");

        // A bare placement is already usable, so authoring can start with one word per metatile.
        check(parse_shape_line("03 $1a upright", 5, map, mt, spec, error) && spec.height == 0.0f &&
                  spec.facing == Facing::kAuto,
              "a bare upright is aspect-correct and works its facing out from its footprint");

        check(!parse_shape_line("0d $2c uprght", 7, map, mt, spec, error),
              "a misspelt placement is REJECTED, not skipped");
        check(error.find("uprght") != std::string::npos, "the rejection names the bad token");
        check(!parse_shape_line("0d $2c upright wobble=3", 8, map, mt, spec, error),
              "an unknown key is REJECTED, not ignored");
        check(!parse_shape_line("0d $2c upright h=high", 9, map, mt, spec, error), "a non-numeric value is REJECTED");
        // MULTI-MAP KEYS: the maps sharing one tileset get one decision. Both directions, plus
        // the refusal — a caller that cannot take extra maps must ERROR, never silently keep the
        // first and drop the rest, which would author one map and leave the others looking done.
        {
            std::vector<int> more;
            check(parse_shape_line("02,04,05,06 $28 upright", 20, map, mt, spec, error, &more) && map == 0x02 &&
                      more == std::vector<int>{0x04, 0x05, 0x06} && mt == 0x28,
                  "a comma-separated map list parses to every map it names");
            check(parse_shape_line("03 $28 upright", 21, map, mt, spec, error, &more) && map == 0x03 && more.empty(),
                  "a single map leaves the extra-map list empty");
            check(!parse_shape_line("02,04 $28 upright", 22, map, mt, spec, error),
                  "a multi-map key with nowhere to put the extras is refused, not truncated");
            check(!parse_shape_line("02,zz $28 upright", 23, map, mt, spec, error, &more),
                  "a bad map inside the list is refused");
            check(!parse_shape_line("02, $28 upright", 24, map, mt, spec, error, &more),
                  "an empty entry in the list is refused");
        }
        check(!parse_shape_line("zz $2c upright", 10, map, mt, spec, error), "a bad map index is REJECTED");
        check(!parse_shape_line("0d $2c", 11, map, mt, spec, error), "a line with no placement is REJECTED");
        check(!parse_shape_line("0d $2c upright depth=2", 12, map, mt, spec, error),
              "a depth outside the object is REJECTED");
        check(!parse_shape_line("0d $2c upright level=-1", 13, map, mt, spec, error),
              "a negative manual ground level is REJECTED");
        // A key the placement ignores is a mistake about what the placement does, and accepting it
        // silently means tuning a number that changes nothing.
        check(!parse_shape_line("0d $00 flat h=1.0", 14, map, mt, spec, error),
              "a height on a FLAT picture is REJECTED rather than silently ignored");

        // A table that cannot be read must FAIL, not come back empty: "0 authored shapes" from a
        // missing file is indistinguishable from a project where nothing has been authored yet.
        ShapeTable missing;
        check(!missing.load("does/not/exist/shapes.txt", error),
              "a missing shape table is an error, not an empty table");
        check(!missing.loaded(), "a failed load leaves the table unusable");
        check(missing.find(0x0d, 0x2c) == nullptr, "an unloaded table authors nothing");
    }

    // ── entity-anchored billboards ────────────────────────────────────────────────────────────
    // Two 16px characters touch vertically. OAM-only grouping used to merge all four sprite
    // pieces into one billboard; the state positions are the discriminator that must split them.
    {
        std::array<std::uint8_t, 160> oam{};
        const auto put = [&](int i, int x, int y, int tile) {
            oam[i * 4]     = static_cast<std::uint8_t>(y + 16);
            oam[i * 4 + 1] = static_cast<std::uint8_t>(x + 8);
            oam[i * 4 + 2] = static_cast<std::uint8_t>(tile);
        };
        put(0, 72, 64, 0x20);
        put(1, 80, 64, 0x22); // player, two adjacent pieces
        put(2, 72, 80, 0x24);
        put(3, 80, 80, 0x26); // enemy, touching the player vertically
        const std::array<ffa::world::CharacterLocate, 2> people{{{80, 64, true, false}, {80, 80, false, false}}};
        const auto batch = ffa::world::build_sprite_batch(oam, true, false, people);
        check(batch.characters == 2 && batch.entity_owned_entries == 4,
              "touching OAM characters stay separate when their entities identify them");
        check(batch.player_found && batch.player_match_px <= 16,
              "the player camera still anchors to its own entity-owned billboard");

        ffa::world::RoomMesh elevated;
        elevated.walk_surface[80 * ffa::world::RoomMesh::kSurfaceW + 80] = 0.75f;
        const auto raised = ffa::world::build_sprite_batch(oam, true, true, people, &elevated);
        check(raised.shadow_vertices == 12 && std::abs(raised.vertices.front().y - 0.77f) < 0.0001f &&
                  std::abs(raised.vertices[raised.shadow_vertices].y - 0.75f) < 0.0001f,
              "a sprite's feet and its contact shadow follow the model surface at its OAM anchor");
    }

    // ── hand-woven models ───────────────────────────────────────────────────────────────────────
    // The geometry, which up to now had only been looked at. What a wrong emitter still LOOKS fine
    // doing: culling nothing (a solid block costs six faces per voxel instead of the surface),
    // placing a model in a cell's corner, or drawing a grouped model once per cell.
    {
        std::string error;
        int map = 0, mt = 0;
        ffa::world::ShapeSpec spec;
        check(ffa::world::parse_shape_line("03 $1d model model=stool", 1, map, mt, spec, error) &&
                  spec.shape == ffa::world::Shape::kModel && spec.model == "stool",
              "a model placement parses and carries its name");
        check(!ffa::world::parse_shape_line("03 $1d model", 2, map, mt, spec, error),
              "a model placement with no model= is REJECTED — it names nothing to draw");
        check(!ffa::world::parse_shape_line("03 $1d voxel h=1", 3, map, mt, spec, error),
              "the removed pixel-extrusion placement is REJECTED");
        check(ffa::world::parse_shape_line("03 $1d model model=x floor=$38", 4, map, mt, spec, error) &&
                  spec.floor_metatile == 0x38,
              "floor= names the metatile whose picture lies underneath");
        check(!ffa::world::parse_shape_line("03 $1d model model=x floor=zz", 5, map, mt, spec, error),
              "a floor= that is not a metatile index is REJECTED");
        check(ffa::world::parse_shape_line("03 $1d model model=x surface=walk", 6, map, mt, spec, error) &&
                  spec.walk_surface,
              "surface=walk explicitly marks a model as a character walk surface");
        check(!ffa::world::parse_shape_line("03 $1d flat surface=walk", 7, map, mt, spec, error),
              "surface=walk on a non-model is REJECTED rather than ignored");
        check(!ffa::world::parse_shape_line("03 $1d flat raise=1,2", 8, map, mt, spec, error),
              "raise= is REJECTED instead of silently restoring procedural extrusion");
    }

    // The mesh a model actually produces. Built through the real path — a real authored table and
    // a real library — because the interesting failures are in the wiring, not in the arithmetic.
    {
        using namespace ffa::world;
        // A 2x2x2 solid cube of one colour. Every voxel has exactly three exposed faces, so the
        // whole surface is 24 faces: a culling emitter says 24 and one that culls nothing says 48.
        VoxModel cube;
        cube.size_x = cube.size_y = cube.size_z = 2;
        cube.palette[1]                         = 0xFF808080u;
        for (int z = 0; z < 2; ++z)
            for (int y = 0; y < 2; ++y)
                for (int x = 0; x < 2; ++x)
                    cube.voxels.push_back(
                        {static_cast<std::uint8_t>(x), static_cast<std::uint8_t>(y), static_cast<std::uint8_t>(z), 1});
        cube.occupancy.assign(8, 1);
        check(cube.solid(1, 1, 1) && !cube.solid(2, 0, 0), "a model knows which of its own cells are solid");

        VoxLibrary lib;
        lib.insert("cube", cube);

        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[0]  = 0x10;             // one lone model cell
        tiles[11] = tiles[21] = 0x20; // two cells of one grouped model, stacked in z
        tiles[13]             = 0x30; // a model whose name does not resolve
        std::vector<Metatile> mts(0x40);
        std::vector<CellArt> art(kRoomW * kRoomH);

        std::string error;
        ShapeTable table;
        // paint=own: these check the model's own vertex stream and its geometry. The DEFAULT is
        // paint=tile, which paints from the game's pixels and emits into the terrain stream
        // instead; that path is checked separately below.
        check(table.load_text("03 $00 flat\n"
                              "03 $10 model model=cube paint=own surface=walk\n"
                              "03 $20 model model=cube group=thing paint=own\n"
                              "03 $30 model model=missing paint=own\n",
                              "<test>", error),
              "a placement table parses from text");

        const RoomMesh mesh = build_room_mesh(tiles, mts, art, &table, 3, {}, 0.0f, &lib);
        check(mesh.model_drawn == 2, "the lone model and the GROUPED pair are two objects, not three");
        check(mesh.model_requests == 3, "and the unresolved one is still counted as asked for");
        check(mesh.model_faces == 48, "each cube is its 24-face surface, not its 48 raw faces");
        check(mesh.model_vertices.size() == static_cast<std::size_t>(mesh.model_faces) * 6,
              "every face is two triangles");

        // Centred on its footprint. The lone cube is 2/16 of a cell wide in cell (0,0), so it sits
        // around x = 0.5; if it hugged the corner it would be at 0.0..0.125.
        float min_x = 1e9f, max_x = -1e9f, min_y = 1e9f;
        for (const auto& v : mesh.model_vertices) {
            if (v.z > 1.0f) continue; // only the lone cube, which is in the first row
            min_x = std::min(min_x, v.x);
            max_x = std::max(max_x, v.x);
            min_y = std::min(min_y, v.y);
        }
        check(min_x > 0.4f && max_x < 0.6f, "a model narrower than its cell is CENTRED in it");
        check(min_y == 0.0f, "and stands on the floor");
        check(std::abs(mesh.walk_height_at(0.5f, 0.5f) - 0.125f) < 0.0001f && mesh.walk_height_at(1.5f, 1.5f) == 0.0f,
              "an opted-in model records its real occupied height, while ordinary ground stays flat");

        // The unresolved name must not draw and must not blank the cell: its own tile lies flat.
        check(!mesh.vertices.empty(), "an unresolved model still leaves ground under the cell");

        // palette=game: the model must come out in the CELL's colours, not the file's. This is what
        // makes one model right on the DMG image and on the coloured DX image both, and a wrong
        // implementation looks perfectly fine in a screenshot of whichever image it was woven for.
        ShapeTable gp;
        check(gp.load_text("03 $00 flat\n03 $10 model model=cube paint=game\n", "<test>", error), "paint=game parses");
        check(!gp.load_text("03 $10 flat paint=game\n", "<x>", error),
              "paint= on a placement that has no model is REJECTED");

        VoxModel painted   = cube;
        painted.palette[1] = 0xFF0000FFu; // the file says RED
        VoxLibrary plib;
        plib.insert("cube", painted);

        std::vector<float> pal(32 * 3, 0.0f);
        pal[0] = 0.0f;
        pal[1] = 1.0f;
        pal[2] = 0.0f; // palette 0, colour index 0: GREEN
        std::vector<std::uint8_t> one(kRoomW * kRoomH, 0x00);
        one[0] = 0x10;
        ShapeTable op;
        check(op.load_text("03 $00 flat\n03 $10 model model=cube paint=own\n", "<test>", error), "paint=own parses");
        const RoomMesh own  = build_room_mesh(one, mts, art, &op, 3, {}, 0.0f, &plib);
        const RoomMesh game = build_room_mesh(one, mts, art, &gp, 3, {}, 0.0f, &plib, pal);
        check(!own.model_vertices.empty() && !game.model_vertices.empty(), "both models are drawn");
        if (own.model_vertices.empty() || game.model_vertices.empty()) {
            std::println("      (skipping the colour checks: nothing was drawn to check)");
        } else {
            check(own.model_vertices[0].r > 0.9f && own.model_vertices[0].g < 0.1f,
                  "with paint=own the model keeps the colour in the .vox");
            check(game.model_vertices[0].g > 0.9f && game.model_vertices[0].r < 0.1f,
                  "with paint=game it takes the CELL's colour instead");
        }

        // And it follows the palette: the same model, a different scene, a different colour.
        std::vector<float> other(32 * 3, 0.0f);
        other[2]          = 1.0f; // now colour index 0 is BLUE
        const RoomMesh dx = build_room_mesh(one, mts, art, &gp, 3, {}, 0.0f, &plib, other);
        check(!dx.model_vertices.empty() && dx.model_vertices[0].b > 0.9f && dx.model_vertices[0].g < 0.1f,
              "and re-colours when the scene's palette changes — which is what DX is");

        // paint=tile, the DEFAULT and the point of the whole thing: the model is coloured by the
        // game's own tile pixels, so its faces go into the TERRAIN stream where a colour index is
        // resolved against the live palette, and NOT into the model stream at all.
        ShapeTable tp;
        check(tp.load_text("03 $00 flat\n03 $10 model model=cube\n", "<test>", error),
              "paint defaults to tile with no key at all");
        // Every atlas pixel a DIFFERENT index, so "which pixel did this face sample" is a question
        // the test can actually answer. A uniform atlas cannot tell a correct lookup from one that
        // reads pixel (0,0) for everything — which is exactly the mutation that first slipped
        // through here.
        std::vector<std::uint8_t> pixels(128 * 256);
        for (std::size_t i = 0; i < pixels.size(); ++i) pixels[i] = static_cast<std::uint8_t>(i & 3);
        std::vector<CellArt> art2(kRoomW * kRoomH);
        const RoomMesh tiled = build_room_mesh(one, mts, art2, &tp, 3, pixels, 0.0f, &plib);
        check(tiled.model_vertices.empty(), "a tile-painted model puts NOTHING in the model stream");
        check(tiled.model_faces == 24, "and its 24-face surface goes into the terrain stream");
        // The cube is 2x2 voxels in plan, so it stands over exactly FOUR pixels of the tile and
        // must sample four DISTINCT texels — one per column, every face of a column sharing its
        // own. One distinct texel means the lookup is reading the same pixel for everything; more
        // than four means a face is sampling a pixel its column does not stand on. The flat ground
        // quads are excluded by taking only vertices above the floor.
        std::set<std::pair<float, float>> texels;
        for (const auto& v : tiled.vertices) {
            if (v.y <= 0.0f) continue;
            texels.insert({v.u, v.v});
        }
        check(texels.size() == 4,
              std::format("the 2x2 model samples one texel per column — 4 distinct, saw {}", texels.size()));

        // Without the tile pixels it must draw NOTHING and say so, never fall back to the file's
        // colours: a model silently painted in its own colours looks like a working model.
        const RoomMesh starved = build_room_mesh(one, mts, art2, &tp, 3, {}, 0.0f, &plib);
        check(starved.model_faces == 0 && starved.model_vertices.empty(),
              "with no tile pixels a tile-painted model draws nothing rather than guessing");
    }

    // ── the tile-collision rule (world/collision.h) ────────────────────────────────────────────
    //
    // Every branch of checkTileCollision gets a case, because the branch that was MISSING is
    // exactly what stalled the earlier fit at 96.9% (issue #29). A test that only covered "$30 is
    // walkable" would pass against the old one-line predicate too, and prove nothing.
    {
        using ffa::world::Passability;
        using ffa::world::tile_collision;
        const auto P = Passability::kPassable;
        const auto B = Passability::kBlocked;
        const auto D = Passability::kDoorDependent;

        // Mode 0 ($192f) ignores the terrain entirely: A=1, Z clear. An all-zero attribute word is
        // the strongest case — if this ever returns blocked, the branch has been dropped.
        check(tile_collision(0, 0x0000, 0, 0) == P, "mode 0 passes even a fully blocking tile");
        // Modes 6 and 7 fall past every `cp` to `xor A,A` ($192b) — Z set, collision — and must do
        // so even when every bit in the word is set.
        check(tile_collision(6, 0xFFFF, 0, 0) == B, "mode 6 blocks even a fully open tile");
        check(tile_collision(7, 0xFFFF, 0, 0) == B, "mode 7 blocks even a fully open tile");

        // Single-mask modes. Each is checked with its OWN bit and with the OTHERS' bits, so a
        // transposed mask fails rather than passing on a word that happens to have several set.
        check(tile_collision(3, 0x0400, 0, 0) == P, "air passes on $400");
        check(tile_collision(3, 0x0200 | 0x0100 | 0x00F0, 0, 0) == B, "air blocks without $400");
        check(tile_collision(4, 0x0200, 0, 0) == P, "mode 4 passes on $200");
        check(tile_collision(4, 0x0400 | 0x0100 | 0x00F0, 0, 0) == B, "mode 4 blocks without $200");
        check(tile_collision(2, 0x0100, 0, 0) == P, "mode 2 passes on $100");
        check(tile_collision(2, 0x0400 | 0x0200 | 0x00F0, 0, 0) == B, "mode 2 blocks without $100");

        // Land, stage one ($1987): neither bit is NOT a plain block — the game branches to
        // getDoorStatus and can still let the object through. Answering kBlocked here would be a
        // fabricated answer, so the distinct third value is the thing under test.
        check(tile_collision(1, 0x0000, 0, 0) == D, "land with neither $10 nor $20 is door-dependent");
        check(tile_collision(1, 0x0F0F & ~0x0030, 3, 3) == D,
              "and that holds regardless of every other bit and of the coordinates");

        // Land, stage two ($1a0b). $30 is open at every quadrant; a rule that only implemented
        // stage one would agree here and nowhere below.
        for (std::uint8_t d = 0; d < 4; ++d) {
            for (std::uint8_t e = 0; e < 4; ++e) {
                check(tile_collision(1, 0x0030, d, e) == P, std::format("land $30 is open at quadrant ({},{})", d, e));
            }
        }
        // $10 alone ($1a28): passable iff (D & E) is odd, D unchanged. All four parities, so an
        // implementation testing D or E alone — or the wrong polarity — fails.
        check(tile_collision(1, 0x0010, 1, 1) == P, "land $10 passes at odd D, odd E");
        check(tile_collision(1, 0x0010, 1, 2) == B, "land $10 blocks at odd D, even E");
        check(tile_collision(1, 0x0010, 2, 1) == B, "land $10 blocks at even D, odd E");
        check(tile_collision(1, 0x0010, 2, 2) == B, "land $10 blocks at even D, even E");
        // $20 alone ($1a20): the same test AFTER `inc D`, so the D parity is inverted and only
        // the D parity. This is the pair that a copy-paste of the $10 branch would get wrong.
        check(tile_collision(1, 0x0020, 2, 1) == P, "land $20 passes at even D, odd E (inc D)");
        check(tile_collision(1, 0x0020, 1, 1) == B, "land $20 blocks at odd D, odd E (inc D)");
        check(tile_collision(1, 0x0020, 2, 2) == B, "land $20 blocks at even D, even E");
        // `inc D` is 8-bit and wraps: D=255 must behave as D=0, not as D=256.
        check(tile_collision(1, 0x0020, 255, 1) == B, "land $20 wraps inc D at 255 like the ROM");

        // Water ($1957) has the same two-stage shape but tests D ALONE — half-tiled in Y only.
        // E is varied across every case to prove it is genuinely not consulted.
        check(tile_collision(5, 0x0000, 1, 1) == B, "water blocks with neither $40 nor $80");
        check(tile_collision(5, 0x00C0, 0, 0) == P, "water $c0 is open");
        check(tile_collision(5, 0x0040, 1, 0) == P, "water $40 passes at odd D");
        check(tile_collision(5, 0x0040, 2, 1) == B, "water $40 blocks at even D");
        check(tile_collision(5, 0x0080, 2, 0) == P, "water $80 passes at even D (inc D)");
        check(tile_collision(5, 0x0080, 1, 1) == B, "water $80 blocks at odd D (inc D)");

        // ── the door path ($1991-$1a0a) ────────────────────────────────────────────────────────
        //
        // Every case below records which cell the branch is expected to CONSULT, not just its
        // verdict. Getting the verdict right off the wrong metatile is the mistake this invites:
        // the E that reaches $19cd has been incremented once at $19d9 and then adjusted again, and
        // a transcription that drops one of those still passes a verdict-only test roughly half
        // the time.
        {
            using ffa::world::DoorContext;
            using ffa::world::kDoorSlots;
            using ffa::world::kDoorStride;
            using ffa::world::kDoorTable;
            int consulted_d = -1, consulted_e = -1;
            DoorContext ctx;
            ctx.metatile_attr = [&](int d, int e) -> std::uint16_t {
                consulted_d = d;
                consulted_e = e;
                return 0x0008; // the bit the path tests, so "passable" means it looked here
            };
            const auto probe = [&](std::uint8_t c, std::uint8_t d, std::uint8_t e) {
                consulted_d = consulted_e = -1;
                ctx.encoding              = 0;
                ctx.dir_flags             = c;
                return tile_collision(1, 0x0000, d, e, &ctx);
            };

            // Vertical move (neither bit 0 nor bit 1 of C). $19f9 tests bit 0 of the ALREADY
            // INCREMENTED E, so an even E passes through to the attribute test and an odd one is
            // blocked outright -- the opposite of what testing the caller's E would give.
            check(probe(0x00, 4, 5) == P && consulted_e == 6,
                  std::format("door: vertical at E=5 consults E+1=6, saw {}", consulted_e));
            check(probe(0x00, 4, 4) == B, "door: vertical at E=4 blocks, because E+1=5 is odd ($19f9)");

            // Horizontal move takes $19bc instead. Bit 7 of C XOR bit 0 of D blocks; with that
            // passed, bit 0 of C picks E+1 (east) or E-1 (west) from the incremented E.
            check(probe(0x01, 4, 5) == P && consulted_e == 7,
                  std::format("door: east consults (E+1)+1=7, saw {}", consulted_e));
            check(probe(0x02, 4, 5) == P && consulted_e == 5,
                  std::format("door: west consults (E+1)-1=5, saw {}", consulted_e));
            check(probe(0x81, 4, 5) == B, "door: C bit 7 set with even D blocks at $19bc ((C>>7) ^ D)");
            check(probe(0x81, 5, 5) == P, "door: C bit 7 set with odd D passes the $19bc parity test");
            // E is a register: west out of column 0 wraps to 255, which is what drives
            // getRoomMetaTileAttributes' bit-7 clamp. Computing it in int would consult -1.
            check(probe(0x02, 4, 255) == P && consulted_e == 255,
                  std::format("door: west from E=255 wraps to 255 like the ROM, saw {}", consulted_e));

            // ONLY bits 0 and 1 of C are horizontal. $19f1 tests exactly those two; bit 2 is the
            // dispatcher's NORTH and must still take the vertical path, and the high flag bits are
            // not direction at all. Without these, widening the test to `c & 0x07` survives.
            check(probe(0x04, 4, 5) == P && consulted_e == 6,
                  std::format("door: C bit 2 (north) is VERTICAL, consults E+1=6, saw {}", consulted_e));
            check(probe(0x04, 4, 4) == B, "door: north at E=4 blocks on the $19f9 parity, like any vertical move");
            check(probe(0x08, 4, 5) == P && consulted_e == 6,
                  "door: C bit 3 is not a direction bit and does not reach $19bc");
            // C = 12 is bits 2 and 3 together, an observed real value (instrument I007).
            check(probe(0x0C, 4, 4) == B, "door: C=$0c stays vertical");

            // The verdict is the $08 bit of the CONSULTED metatile, not of the ANDed pair.
            ctx.metatile_attr = [&](int, int) -> std::uint16_t { return 0x0000; };
            check(probe(0x00, 4, 5) == B, "door: clear $08 on the consulted metatile blocks");

            // ── encoding 1: the door-location table decides, and it REPLACES C ────────────────
            //
            // The table is 8 records of 8 bytes from $2221; bytes 0-1 and 2-3 of each are two
            // (x, y) METATILE pairs. A hand-built one here, so the expected slot mask is known.
            // Restore the RECORDING lookup: the encoding-0 block above swapped in one that ignores
            // its arguments, and with that left in place consulted_e stays -1 and every assertion
            // about WHICH cell was consulted fails for a reason unrelated to the code.
            ctx.metatile_attr = [&](int d, int e) -> std::uint16_t {
                consulted_d = d;
                consulted_e = e;
                return 0x0008;
            };
            ctx.encoding = 1;
            std::vector<std::uint8_t> table(kDoorSlots * kDoorStride, 0xEE);
            const auto put = [&](int slot, int pair, std::uint8_t x, std::uint8_t y) {
                table[slot * kDoorStride + pair * 2]     = x;
                table[slot * kDoorStride + pair * 2 + 1] = y;
            };
            ctx.rom_byte = [&](std::uint16_t a) -> std::uint8_t {
                const int i = a - kDoorTable;
                return (i >= 0 && i < static_cast<int>(table.size())) ? table[i] : 0xEE;
            };
            const auto enc1 = [&](std::uint8_t c, std::uint8_t d, std::uint8_t e) {
                consulted_d = consulted_e = -1;
                ctx.dir_flags             = c;
                return tile_collision(1, 0x0000, d, e, &ctx);
            };

            // A cell in NO record sends the game into $199c, which runs the half-tile stage on the
            // SINGLE metatile: attr $0008 has neither $10 nor $20, so parity(D & E) decides and
            // 4 & 5 = 4 is even -> blocked.
            check(enc1(0x00, 4, 5) == B,
                  "door enc1: a cell absent from the table falls into $199c, not into a decline");

            // D=4,E=5 -> metatile (2,2); the second call uses E+1=6 -> metatile (3,2). Both must be
            // present or the path declines. Slot 0 is mask $08, whose bits 0 and 1 are CLEAR, so
            // this takes the vertical test at $19f1 — on E+1=6, which is even, so it passes.
            put(0, 0, /*x=*/2, /*y=*/2);
            put(0, 1, /*x=*/3, /*y=*/2);
            check(enc1(0x00, 4, 5) == P && consulted_e == 6,
                  std::format("door enc1: slot 0 gives mask $08, vertical test, saw E={}", consulted_e));
            // The caller's C is IGNORED here — it was overwritten by the table lookup. Passing a
            // C whose bit 0 is set must NOT switch to the horizontal test.
            check(enc1(0x01, 4, 5) == P && consulted_e == 6,
                  "door enc1: the caller's C is replaced by the slot mask, not merged with it");

            // Slot 3 is mask $01 (8 -> 4 -> 2 -> 1), whose bit 0 IS set, so the same cell now takes
            // the horizontal test instead. Same coordinates, different branch, purely from which
            // slot matched — which is the whole point of the mask.
            put(0, 0, 0xEE, 0xEE);
            put(0, 1, 0xEE, 0xEE);
            // Slot 3's mask is $01 (the sequence is 8, 4, 2, 1), whose bit 0 IS set, so the same
            // cell now takes the HORIZONTAL test instead. Both lookups must land on a FIRST pair,
            // or bit 7 gets set and $19bc's parity decides instead — which is the next case.
            // Slot 7 is used for the second lookup because the mask WRAPS every four slots
            // (`ld C,$08` at $23aa), so slot 7 is also $01.
            put(3, 0, 2, 2);
            put(7, 0, 3, 2);
            check(enc1(0x00, 4, 5) == P && consulted_e == 7,
                  std::format("door enc1: mask $01 takes the horizontal test, saw E={}", consulted_e));
            // The wrap itself: slot 7 must behave as slot 3 does, not run off the end of the mask.
            put(3, 0, 0xEE, 0xEE);
            put(7, 0, 2, 2);
            put(3, 0, 3, 2);
            check(enc1(0x00, 4, 5) == P && consulted_e == 7,
                  "door enc1: the slot mask wraps 8,4,2,1,8,4,2,1 — slot 7 matches slot 3");

            // Matching a record's SECOND pair sets bit 7, which $19bc XORs against D. Slot 3's
            // second pair with an even D must therefore BLOCK where the first pair passed.
            // Bit 7 must come from the FIRST lookup, because the second one's C is discarded by the
            // push/pop at $19d8/$19e3. So put the match on slot 3's SECOND pair.
            for (auto& b : table) b = 0xEE;
            put(3, 1, 2, 2); // first lookup hits a second pair -> C = $01 | $80
            put(7, 0, 3, 2); // second lookup must hit, but its C is thrown away
            check(enc1(0x00, 4, 5) == B,
                  "door enc1: a FIRST-lookup second-pair match sets bit 7 and $19bc's parity blocks");
            // ... and with an ODD D the same bit 7 passes, so it is the XOR that decides rather
            // than bit 7 blocking outright. D=5 is still metatile row 2, so the table still hits.
            check(enc1(0x00, 5, 5) == P, "door enc1: bit 7 XORs against D — odd D passes where even D blocked");

            // ASYMMETRIC coordinates, because every case above happens to use metatile (2,2) or a
            // pair that fails the same way when x and y are swapped — a transposed comparison
            // survives all of them. Here D=4,E=7 is metatile (x=3, y=2), so a swap looks up (2,3),
            // finds nothing, and declines instead of answering.
            for (auto& b : table) b = 0xEE;
            put(3, 0, /*x=*/3, /*y=*/2);
            put(7, 0, /*x=*/4, /*y=*/2);
            check(enc1(0x00, 4, 7) == P, "door enc1: the table is keyed (x, y) — E is compared first, then D");
            for (auto& b : table) b = 0xEE;
            put(3, 0, /*x=*/2, /*y=*/3);
            put(7, 0, /*x=*/2, /*y=*/4);
            // A transposed entry does not match, so this drops into $199c and blocks on the
            // single-metatile parity — a different answer from the P above, which is what makes
            // the key order observable.
            check(enc1(0x00, 4, 7) == B, "door enc1: a transposed table entry does NOT match — proves the key order");

            // ── $199c: the branch taken when the FIRST lookup misses ──────────────────────────
            //
            // Two things distinguish it and both are easy to get backwards. It runs the ordinary
            // half-tile stage on the SINGLE metatile first, and its second getDoorStatus KEEPS its
            // effect on C — where the $19d8 branch pushes BC around the call and throws it away.
            for (auto& b : table) b = 0xEE;
            // First lookup misses (nothing at metatile (2,2)); the single-metatile stage must run.
            // attr $0030 is open at every quadrant, so it passes and the branch continues.
            ctx.metatile_attr = [&](int d, int e) -> std::uint16_t {
                consulted_d = d;
                consulted_e = e;
                return 0x0030;
            };
            check(enc1(0x00, 4, 5) == B,
                  "door $199c: first lookup misses, second misses too -> C is $08, bit 3 blocks");

            // Now let the SECOND lookup hit slot 3 (mask $01). Its C survives here, so bits 2 and 3
            // are clear and control reaches $19bc. If C were discarded as it is on the other
            // branch, the miss value $08 would block instead.
            put(3, 0, /*x=*/3, /*y=*/2);
            ctx.metatile_attr = [&](int d, int e) -> std::uint16_t {
                consulted_d = d;
                consulted_e = e;
                return 0x0038; // $30 open for the half-tile stage, $08 set for the door verdict
            };
            check(enc1(0x00, 4, 5) == P && consulted_e == 7,
                  std::format("door $199c: the second lookup's C SURVIVES here, saw E={}", consulted_e));

            // The half-tile stage must run BEFORE the door tests, and the only way to see that is a
            // case where it blocks while the door test would have passed. attr $0008 has neither
            // $10 nor $20, so parity(D & E) decides and 4 & 5 = 4 is even -> blocked; but bit 3 is
            // set, so if the stage were skipped the door verdict would say passable.
            for (auto& b : table) b = 0xEE;
            put(3, 0, /*x=*/3, /*y=*/2); // second lookup hits, so only the stage blocks
            ctx.metatile_attr = [&](int, int) -> std::uint16_t { return 0x0008; };
            check(enc1(0x00, 4, 5) == B,
                  "door $199c: the half-tile stage runs FIRST and can block a door that would pass");

            // attr $0038 passes the half-tile stage ($10 and $20 both set) and has $08 for the door
            // verdict, so from here the C bits alone decide. Slot 1 is mask $04 and slot 0 is $08 —
            // the two the branch rejects at $19b4 and $19b8.
            ctx.metatile_attr = [&](int d, int e) -> std::uint16_t {
                consulted_d = d;
                consulted_e = e;
                return 0x0038;
            };
            for (auto& b : table) b = 0xEE;
            put(1, 0, 3, 2);
            check(enc1(0x00, 4, 5) == B, "door $199c: bit 2 of C (slot mask $04) blocks at $19b4");
            for (auto& b : table) b = 0xEE;
            put(0, 0, 3, 2);
            check(enc1(0x00, 4, 5) == B, "door $199c: bit 3 of C (slot mask $08) blocks at $19b8");
            for (auto& b : table) b = 0xEE;
            put(2, 0, 3, 2); // mask $02: neither bit set, so it continues
            check(enc1(0x00, 4, 5) == P, "door $199c: mask $02 clears both tests and reaches $19bc");

            // BOTH lookups miss. C must be the $08 the loop leaves behind, NOT the caller's
            // direction bits — bit 3 then blocks. Passing dir_flags=$01 makes the difference
            // visible: keeping the caller's C would clear both tests and pass.
            for (auto& b : table) b = 0xEE;
            check(enc1(0x01, 4, 5) == B, "door $199c: a missed lookup leaves C=$08, not the caller's direction bits");

            ctx.rom_byte  = nullptr;
            ctx.dir_flags = 0;
            check(tile_collision(1, 0x0000, 4, 5, &ctx) == ffa::world::Passability::kDoorDependent,
                  "door enc1: without the table, decline rather than read nothing and answer");
            // And with no context at all, the old behaviour is unchanged.
            check(tile_collision(1, 0x0000, 4, 5) == ffa::world::Passability::kDoorDependent,
                  "door: no context still returns kDoorDependent");
        }

        // land_class must partition the whole 16-bit space: every word falls in exactly one class,
        // and the class agrees with what tile_collision does at a quadrant where it can differ.
        using ffa::world::land_class;
        using ffa::world::LandClass;
        int open = 0, half = 0, door = 0;
        for (int bits = 0; bits < 4; ++bits) {
            const std::uint16_t w = static_cast<std::uint16_t>(bits << 4);
            switch (land_class(w)) {
            case LandClass::kOpen: ++open; break;
            case LandClass::kHalfParity: ++half; break;
            case LandClass::kDoorDependent: ++door; break;
            }
        }
        check(open == 1 && half == 2 && door == 1,
              std::format("land_class partitions the $30 field 1/2/1, saw {}/{}/{}", open, half, door));
        check(land_class(0xFFCF) == LandClass::kDoorDependent,
              "land_class looks at $30 only, not at the bits around it");
    }

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
