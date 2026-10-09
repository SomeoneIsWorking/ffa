#include <cmath>
#include <print>
#include <string>

#include "app/native_game_session.h"
#include "world/authored_world_geometry.h"
#include "world/voxel_scale.h"

namespace {

int checks   = 0;
int failures = 0;

void check(bool condition, std::string_view description) {
    ++checks;
    if (condition) return;
    ++failures;
    std::println("FAIL  {}", description);
}

bool near(float left, float right) { return std::abs(left - right) < 0.001f; }

} // namespace

int main() {
    // Supports, source projection and the vine corridor: the FFA-staged long-cliff rooms fixture.
    ffa::world::TerrainLayoutLibrary layouts;
    std::string error;
    check(layouts.load("tests/fixtures/terrain_long_cliff", error), "the long-cliff fixture loads");
    const ffa::world::TerrainLayout* clearing = layouts.find(0, 8, 5);
    check(clearing != nullptr && clearing->owns_all_cell_levels() && clearing->facades().empty() &&
              clearing->cell_level(0, 0) == 0.0f,
          "a complete flat clearing is valid without inventing a facade");
    check(near(ffa::world::kWorldVoxelSize, 1.0f / 16.0f), "the authored world uses one 1/16-cell voxel size");
    check(near(ffa::game::NativeSimulation::kPlayerStep, ffa::world::kWorldVoxelSize),
          "native movement advances by exactly one world voxel");

    ffa::world::AuthoredWorldGeometry world(0, 16, 16, std::move(layouts));
    const auto room = world.room_coordinates_at(77.0f, 44.5f);
    check(room && room->x == 7 && room->y == 5, "authored world maps source coordinates to room ownership");
    check(!world.room_coordinates_at(160.0f, 44.5f), "authored world rejects positions beyond its authored map extent");
    check(world.floor_below(1.0f, 1.0f, 0.0f) == 0.0f, "unraised authored rooms have an explicit base floor");
    check(world.floor_below(77.0f, 44.5f, 1.0f) == 0.0f && world.floor_below(77.0f, 44.5f, 3.0f) == 3.0f,
          "the authored lower-east support is selected only when the query reaches its level");

    const ffa::world::TerrainPoint projected = world.project(77.0f, 44.5f);
    check(near(projected.y, 3.0f) && near(projected.z, 47.5f),
          "source-projected support raises the visual anchor without changing source navigation coordinates");
    const ffa::world::TerrainPoint climbing = world.project(77.5f, 44.5f);
    check(climbing.climbing && climbing.y > 0.0f && climbing.y < 3.0f,
          "an authored climb corridor supplies an intermediate visual height");

    std::optional<ffa::app::NativeGameSession> session = ffa::app::NativeGameSession::spawn(world, 77.0f, 44.5f, 3.0f);
    check(session.has_value(), "the authored spawn resolves against its support floor");
    if (session) {
        session->tick({.right = true});
        const auto snapshot = session->snapshot();
        check(snapshot && near(snapshot->player.position.x, 77.0625f) && near(snapshot->player.position.y, 3.0f),
              "native FFA movement advances one pixel while retaining authored support height");
    }

    std::println("{} authored-world check(s), {} failed", checks, failures);
    return failures == 0 ? 0 : 1;
}
