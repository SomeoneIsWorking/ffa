// World tests: the C++ ROM reader must agree with the Python pipeline that is verified against the
// running game, and the mesh builder must not silently invent geometry.

#include <print>
#include <string>
#include <vector>

#include "world/diorama_mesh.h"
#include "world/rom_data.h"

namespace {
int g_checks = 0, g_failures = 0;
void check(bool cond, std::string_view what) {
    ++g_checks;
    if (!cond) { ++g_failures; std::println("FAIL  {}", what); }
}
}  // namespace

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
    mts[0].attr_a = 0x00;  // blocks land, water and air
    mts[0].attr_b = 0x00;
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

    mts[0].attr_b = 0x04;  // kMaskAir: blocks land but a flying object passes over
    check(ffa::world::build_room_mesh(tiles, mts, {}, nullptr, 0).cells[0].rom_class ==
              ffa::world::RomClass::kBlocksLandOnly,
          "a cell that blocks land but not air is reported as furniture-like");
    mts[0].attr_a = 0x30;  // land-passable
    check(ffa::world::build_room_mesh(tiles, mts, {}, nullptr, 0).cells[0].rom_class ==
              ffa::world::RomClass::kWalkable,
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

        check(parse_shape_line("0d $2c upright h=0.6 face=x+ group=rock # boulder", 1, map, mt,
                               spec, error),
              "a well-formed authored line parses");
        check(map == 0x0d && mt == 0x2c, "the map and metatile are read as hex");
        check(spec.shape == Shape::kUpright, "the placement name is read");
        check(spec.height == 0.6f, "the tuning keys are read");
        check(spec.facing == Facing::kXPlus, "face=x+ is read");
        check(spec.group == "rock", "the group is read");
        check(spec.note == "boulder", "the authoring note is kept, not discarded");

        check(parse_shape_line("* $52 flat", 2, map, mt, spec, error) && map == -1,
              "'*' means every map");
        check(parse_shape_line("  # just a comment", 3, map, mt, spec, error) && mt == -1,
              "a comment line yields no entry and is not an error");
        check(parse_shape_line("", 4, map, mt, spec, error) && mt == -1,
              "a blank line yields no entry and is not an error");

        // A bare placement is already usable, so authoring can start with one word per metatile.
        check(parse_shape_line("03 $1a upright", 5, map, mt, spec, error) && spec.height == 0.0f &&
                  spec.facing == Facing::kAuto,
              "a bare upright is aspect-correct and works its facing out from its footprint");
        check(parse_shape_line("0d $2c upright art=boulder-hd", 6, map, mt, spec, error) &&
                  spec.art == "boulder-hd",
              "an object can name hand-designed replacement art");

        check(!parse_shape_line("0d $2c uprght", 7, map, mt, spec, error),
              "a misspelt placement is REJECTED, not skipped");
        check(error.find("uprght") != std::string::npos, "the rejection names the bad token");
        check(!parse_shape_line("0d $2c upright wobble=3", 8, map, mt, spec, error),
              "an unknown key is REJECTED, not ignored");
        check(!parse_shape_line("0d $2c upright h=high", 9, map, mt, spec, error),
              "a non-numeric value is REJECTED");
        check(!parse_shape_line("zz $2c upright", 10, map, mt, spec, error),
              "a bad map index is REJECTED");
        check(!parse_shape_line("0d $2c", 11, map, mt, spec, error),
              "a line with no placement is REJECTED");
        check(!parse_shape_line("0d $2c upright depth=2", 12, map, mt, spec, error),
              "a depth outside the object is REJECTED");
        // A key the placement ignores is a mistake about what the placement does, and accepting it
        // silently means tuning a number that changes nothing.
        check(!parse_shape_line("0d $00 flat h=1.0", 13, map, mt, spec, error),
              "a height on a FLAT picture is REJECTED rather than silently ignored");
        check(!parse_shape_line("0d $00 hidden art=x", 14, map, mt, spec, error),
              "art on a HIDDEN cell is REJECTED — it draws nothing to replace");

        // A table that cannot be read must FAIL, not come back empty: "0 authored shapes" from a
        // missing file is indistinguishable from a project where nothing has been authored yet.
        ShapeTable missing;
        check(!missing.load("does/not/exist/shapes.txt", error),
              "a missing shape table is an error, not an empty table");
        check(!missing.loaded(), "a failed load leaves the table unusable");
        check(missing.find(0x0d, 0x2c) == nullptr, "an unloaded table authors nothing");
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
        check(!ffa::world::parse_shape_line("03 $1d voxel h=1 model=stool", 3, map, mt, spec, error),
              "model= on a placement that never draws one is REJECTED");
        check(ffa::world::parse_shape_line("03 $1d model model=x floor=$38", 4, map, mt, spec,
                                           error) && spec.floor_metatile == 0x38,
              "floor= names the metatile whose picture lies underneath");
        check(!ffa::world::parse_shape_line("03 $1d model model=x floor=zz", 5, map, mt, spec,
                                            error),
              "a floor= that is not a metatile index is REJECTED");
    }

    // The mesh a model actually produces. Built through the real path — a real authored table and
    // a real library — because the interesting failures are in the wiring, not in the arithmetic.
    {
        using namespace ffa::world;
        // A 2x2x2 solid cube of one colour. Every voxel has exactly three exposed faces, so the
        // whole surface is 24 faces: a culling emitter says 24 and one that culls nothing says 48.
        VoxModel cube;
        cube.size_x = cube.size_y = cube.size_z = 2;
        cube.palette[1] = 0xFF808080u;
        for (int z = 0; z < 2; ++z)
            for (int y = 0; y < 2; ++y)
                for (int x = 0; x < 2; ++x)
                    cube.voxels.push_back({static_cast<std::uint8_t>(x),
                                           static_cast<std::uint8_t>(y),
                                           static_cast<std::uint8_t>(z), 1});
        cube.occupancy.assign(8, 1);
        check(cube.solid(1, 1, 1) && !cube.solid(2, 0, 0),
              "a model knows which of its own cells are solid");

        VoxLibrary lib;
        lib.insert("cube", cube);

        std::vector<std::uint8_t> tiles(kRoomW * kRoomH, 0x00);
        tiles[0] = 0x10;                       // one lone model cell
        tiles[11] = tiles[21] = 0x20;          // two cells of one grouped model, stacked in z
        tiles[13] = 0x30;                      // a model whose name does not resolve
        std::vector<Metatile> mts(0x40);
        std::vector<CellArt> art(kRoomW * kRoomH);

        std::string error;
        ShapeTable table;
        check(table.load_text("03 $00 flat\n"
                              "03 $10 model model=cube\n"
                              "03 $20 model model=cube group=thing\n"
                              "03 $30 model model=missing\n",
                              "<test>", error),
              "a placement table parses from text");

        const RoomMesh mesh = build_room_mesh(tiles, mts, art, &table, 3, nullptr, {}, 0.0f, &lib);
        check(mesh.model_drawn == 2,
              "the lone model and the GROUPED pair are two objects, not three");
        check(mesh.model_requests == 3, "and the unresolved one is still counted as asked for");
        check(mesh.model_faces == 48, "each cube is its 24-face surface, not its 48 raw faces");
        check(mesh.model_vertices.size() == static_cast<std::size_t>(mesh.model_faces) * 6,
              "every face is two triangles");

        // Centred on its footprint. The lone cube is 2/16 of a cell wide in cell (0,0), so it sits
        // around x = 0.5; if it hugged the corner it would be at 0.0..0.125.
        float min_x = 1e9f, max_x = -1e9f, min_y = 1e9f;
        for (const auto& v : mesh.model_vertices) {
            if (v.z > 1.0f) continue;          // only the lone cube, which is in the first row
            min_x = std::min(min_x, v.x);
            max_x = std::max(max_x, v.x);
            min_y = std::min(min_y, v.y);
        }
        check(min_x > 0.4f && max_x < 0.6f, "a model narrower than its cell is CENTRED in it");
        check(min_y == 0.0f, "and stands on the floor");

        // The unresolved name must not draw and must not blank the cell: its own tile lies flat.
        check(!mesh.vertices.empty(), "an unresolved model still leaves ground under the cell");

        // palette=game: the model must come out in the CELL's colours, not the file's. This is what
        // makes one model right on the DMG image and on the coloured DX image both, and a wrong
        // implementation looks perfectly fine in a screenshot of whichever image it was woven for.
        ShapeTable gp;
        check(gp.load_text("03 $00 flat\n03 $10 model model=cube palette=game\n", "<test>", error),
              "palette=game parses");
        check(!gp.load_text("03 $10 voxel h=1 palette=game\n", "<x>", error),
              "palette=game on a placement that has no model is REJECTED");

        VoxModel painted = cube;
        painted.palette[1] = 0xFF0000FFu;          // the file says RED
        VoxLibrary plib;
        plib.insert("cube", painted);

        std::vector<float> pal(32 * 3, 0.0f);
        pal[0] = 0.0f; pal[1] = 1.0f; pal[2] = 0.0f;   // palette 0, colour index 0: GREEN
        std::vector<std::uint8_t> one(kRoomW * kRoomH, 0x00);
        one[0] = 0x10;
        const RoomMesh own = build_room_mesh(one, mts, art, &table, 3, nullptr, {}, 0.0f, &plib);
        const RoomMesh game = build_room_mesh(one, mts, art, &gp, 3, nullptr, {}, 0.0f, &plib, pal);
        check(!own.model_vertices.empty() && !game.model_vertices.empty(),
              "both models are drawn");
        check(own.model_vertices[0].r > 0.9f && own.model_vertices[0].g < 0.1f,
              "without palette=game the model keeps the colour in the .vox");
        check(game.model_vertices[0].g > 0.9f && game.model_vertices[0].r < 0.1f,
              "with palette=game it takes the CELL's colour instead");

        // And it follows the palette: the same model, a different scene, a different colour.
        std::vector<float> other(32 * 3, 0.0f);
        other[2] = 1.0f;                                // now colour index 0 is BLUE
        const RoomMesh dx =
            build_room_mesh(one, mts, art, &gp, 3, nullptr, {}, 0.0f, &plib, other);
        check(dx.model_vertices[0].b > 0.9f && dx.model_vertices[0].g < 0.1f,
              "and re-colours when the scene's palette changes — which is what DX is");
    }

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
