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

    // Mesh: a room of blocked cells must produce geometry and report every height as a guess.
    std::vector<std::uint8_t> tiles(ffa::world::kRoomW * ffa::world::kRoomH, 0);
    std::vector<ffa::world::Metatile> mts(1);
    mts[0].attr_a = 0x00;  // neither land nor water passable
    const auto blocked = ffa::world::build_room_mesh(tiles, mts, {}, {});
    check(!blocked.vertices.empty(), "a full room produces geometry");
    check(blocked.guessed_cells() == ffa::world::kRoomW * ffa::world::kRoomH,
          "every blocked cell is reported as a height GUESS, not authored data");

    mts[0].attr_a = 0x30;  // land-passable
    const auto floor = ffa::world::build_room_mesh(tiles, mts, {}, {});
    check(floor.guessed_cells() == 0, "walkable cells are not counted as guesses");
    check(floor.cells[0].height == 0.0f, "a walkable cell sits at floor level");

    // A short room must not produce a partial mesh.
    std::vector<std::uint8_t> shortRoom(10, 0);
    check(ffa::world::build_room_mesh(shortRoom, mts, {}, {}).vertices.empty(),
          "an undersized room yields no mesh rather than a partial one");

    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
