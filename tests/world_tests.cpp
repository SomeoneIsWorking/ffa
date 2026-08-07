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

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
