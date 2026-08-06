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

    // Mesh heights come from the ROM's passability flags, and the two blocked classes must be
    // told apart: a cell that blocks land AND air is a wall, one that blocks only land is
    // furniture. Both directions are exercised, so a classifier stuck on one answer fails here.
    std::vector<std::uint8_t> tiles(ffa::world::kRoomW * ffa::world::kRoomH, 0);
    std::vector<ffa::world::Metatile> mts(1);
    mts[0].attr_a = 0x00;  // blocks land, water and air
    mts[0].attr_b = 0x00;
    const auto tall = ffa::world::build_room_mesh(tiles, mts, {});
    check(!tall.vertices.empty(), "a full room produces geometry");
    check(tall.classed_cells() == ffa::world::kRoomW * ffa::world::kRoomH,
          "every blocked cell is reported as classed from passability, not authored data");
    check(tall.cells[0].source == ffa::world::HeightSource::kTallBlock,
          "a cell that blocks air is TALL");

    mts[0].attr_b = 0x04;  // kMaskAir: blocks land but a flying object passes over
    const auto low = ffa::world::build_room_mesh(tiles, mts, {});
    check(low.cells[0].source == ffa::world::HeightSource::kLowObstacle,
          "a cell that blocks land but not air is LOW");
    check(low.cells[0].height < tall.cells[0].height,
          "a low obstacle stands lower than a wall");

    mts[0].attr_a = 0x30;  // land-passable
    const auto floor = ffa::world::build_room_mesh(tiles, mts, {});
    check(floor.classed_cells() == 0, "walkable cells are not counted as raised");
    check(floor.cells[0].height == 0.0f, "a walkable cell sits at floor level");

    // A short room must not produce a partial mesh.
    std::vector<std::uint8_t> shortRoom(10, 0);
    check(ffa::world::build_room_mesh(shortRoom, mts, {}).vertices.empty(),
          "an undersized room yields no mesh rather than a partial one");

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
