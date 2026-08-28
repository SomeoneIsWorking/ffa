#include "world/aom_world_geometry.h"

#include <array>
#include <bit>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string_view>
#include <vector>

#include "app/native_game_session.h"
#include "app/native_world_navigation.h"
#include "game/native_simulation.h"
#include "world/aom_world_render_mesh.h"

namespace {

int checks   = 0;
int failures = 0;

void check(bool condition, std::string_view message) {
    ++checks;
    if (condition) return;
    ++failures;
    std::cerr << "FAIL: " << message << '\n';
}

template <typename Integer> void append_integer(std::vector<std::uint8_t>& data, Integer value) {
    for (std::size_t index = 0; index < sizeof(Integer); ++index) {
        data.push_back(static_cast<std::uint8_t>(value >> (index * 8U)));
    }
}

void append_float(std::vector<std::uint8_t>& data, float value) {
    append_integer(data, std::bit_cast<std::uint32_t>(value));
}

void append_point(std::vector<std::uint8_t>& data, float x, float y, float z) {
    append_float(data, x);
    append_float(data, y);
    append_float(data, z);
}

std::vector<std::uint8_t> cache_bytes() {
    std::vector<std::uint8_t> data{'F', 'F', 'A', 'A', 'O', 'M', '3', 'D'};
    append_integer<std::uint32_t>(data, 1); // version
    append_integer<std::uint32_t>(data, 0); // map
    append_integer<std::uint32_t>(data, 1); // width
    append_integer<std::uint32_t>(data, 1); // height
    append_integer<std::uint32_t>(data, 1); // rooms
    append_integer<std::uint32_t>(data, 1); // visual triangles
    append_integer<std::uint32_t>(data, 5); // collision triangles
    for (std::uint8_t value = 0; value < 32; ++value) data.push_back(value);
    append_integer<std::uint16_t>(data, 0); // room x
    append_integer<std::uint16_t>(data, 0); // room y
    append_integer<std::uint16_t>(data, 0); // reserved
    append_integer<std::uint16_t>(data, 0); // reserved
    append_integer<std::uint32_t>(data, 0); // visual first
    append_integer<std::uint32_t>(data, 1); // visual count
    append_integer<std::uint32_t>(data, 0); // collision first
    append_integer<std::uint32_t>(data, 5); // collision count
    append_point(data, 0.0f, 0.0f, 0.0f);
    append_point(data, 1.0f, 0.0f, 0.0f);
    append_point(data, 0.0f, 0.0f, 1.0f);
    append_point(data, 0.0f, 2.0f, 0.0f);
    append_point(data, 1.0f, 2.0f, 0.0f);
    append_point(data, 0.0f, 2.0f, 1.0f);
    append_integer<std::uint32_t>(data, 7);
    append_point(data, 0.0f, 5.0f, 0.0f);
    append_point(data, 1.0f, 5.0f, 0.0f);
    append_point(data, 0.0f, 5.0f, 1.0f);
    append_integer<std::uint32_t>(data, 1);
    append_point(data, 0.0f, 9.0f, 0.0f);
    append_point(data, 1.0f, 9.0f, 0.0f);
    append_point(data, 0.0f, 9.0f, 1.0f);
    append_integer<std::uint32_t>(data, 8); // not a floor mask
    append_point(data, 0.5f, 1.0f, 0.0f);
    append_point(data, 0.5f, 3.0f, 0.0f);
    append_point(data, 0.5f, 3.0f, 1.0f);
    append_integer<std::uint32_t>(data, 2); // mixed class, vertical wall
    append_point(data, 0.5f, 1.0f, 0.0f);
    append_point(data, 0.5f, 3.0f, 1.0f);
    append_point(data, 0.5f, 1.0f, 1.0f);
    append_integer<std::uint32_t>(data, 2);
    return data;
}

void write_file(const std::filesystem::path& path, const std::vector<std::uint8_t>& data) {
    std::ofstream output(path, std::ios::binary);
    output.write(reinterpret_cast<const char*>(data.data()), static_cast<std::streamsize>(data.size()));
}

} // namespace

int main(int argc, char** argv) {
    const std::filesystem::path root = std::filesystem::current_path() / "scratch" / "tests";
    std::filesystem::create_directories(root);
    const std::filesystem::path valid_path    = root / "aom-world-valid.bin";
    const std::filesystem::path bad_path      = root / "aom-world-truncated.bin";
    const std::filesystem::path trailing_path = root / "aom-world-trailing.bin";
    const std::vector<std::uint8_t> valid     = cache_bytes();
    write_file(valid_path, valid);
    write_file(bad_path, {valid.begin(), valid.end() - 1});
    std::vector<std::uint8_t> trailing = valid;
    trailing.push_back(0);
    write_file(trailing_path, trailing);

    const ffa::world::AomWorldGeometry world = ffa::world::AomWorldGeometry::load(valid_path);
    check(world.width() == 1 && world.height() == 1, "loads the declared complete room grid");
    check(world.rooms().size() == 1 && world.visual_triangles().size() == 1 && world.collision_triangles().size() == 5,
          "preserves exact room and triangle denominators");
    check(world.source_sha256()[31] == 31, "preserves the source archive identity");
    check(world.room_at(0.5f, 0.5f) != nullptr && world.room_at(10.0f, 0.5f) == nullptr,
          "maps X/Z positions to bounded room ownership");
    const std::vector<float> floors = world.floor_candidates(0.25f, 0.25f);
    check(floors.size() == 2 && floors[0] == 2.0f && floors[1] == 5.0f,
          "returns stacked floor triangles and ignores non-floor masks");
    check(world.floor_below(0.25f, 0.25f, 3.0f) == 2.0f && world.floor_below(0.25f, 0.25f, 6.0f) == 5.0f,
          "selects the highest stacked floor at or below the query height");
    check(world.blocked_xz(0.25f, 0.25f, 0.75f, 0.25f, 2.0f, 1.0f) &&
              !world.blocked_xz(0.25f, 0.25f, 0.25f, 0.75f, 2.0f, 1.0f),
          "mixed-class vertical geometry blocks crossing while its floor does not");

    ffa::app::NativeWorldNavigation navigation(world);
    ffa::game::NativeSimulation simulation({.x = 0.25f, .y = 2.0f, .z = 0.25f});
    for (int tick = 0; tick < 4; ++tick) simulation.tick({.right = true}, navigation);
    check(simulation.player().position.x == 0.4375f && !simulation.player().walking,
          "native fixed-step movement stops at the imported wall without entering it");

    std::optional<ffa::app::NativeGameSession> session = ffa::app::NativeGameSession::spawn(world, 0.25f, 0.25f, 3.0f);
    check(session.has_value() && session->snapshot()->player.position.y == 2.0f,
          "native session rejects arbitrary zero height and grounds an authored spawn");
    session->tick({.down = true});
    const std::optional<ffa::app::NativeSessionSnapshot> snapshot = session->snapshot();
    check(snapshot && snapshot->tick == 1 && snapshot->map == 0 && snapshot->room_x == 0 && snapshot->room_y == 0,
          "native session advances one authoritative tick and reports map-space room ownership");

    const ffa::world::AomSurfacePalette palette{.floor = {0.6f, 0.7f, 0.4f}, .wall = {0.2f, 0.3f, 0.1f}};
    const ffa::world::AomWorldRenderMesh render_mesh = ffa::world::build_aom_world_render_mesh(world, 0, 0, 0, palette);
    check(render_mesh.rooms == 1 && render_mesh.source_triangles == 1 && render_mesh.mesh.model_vertices.size() == 3,
          "native render conversion retains the selected room and source triangle denominator");
    check(render_mesh.mesh.model_vertices[0].x == world.visual_triangles()[0].points[0].x &&
              render_mesh.mesh.model_vertices[0].z == world.visual_triangles()[0].points[0].z,
          "native render conversion preserves exact imported plan geometry");

    bool rejected = false;
    try {
        static_cast<void>(ffa::world::AomWorldGeometry::load(bad_path));
    } catch (const std::runtime_error&) { rejected = true; }
    check(rejected, "rejects a truncated cache instead of accepting partial world geometry");
    rejected = false;
    try {
        static_cast<void>(ffa::world::AomWorldGeometry::load(trailing_path));
    } catch (const std::runtime_error&) { rejected = true; }
    check(rejected, "rejects trailing data instead of accepting an ambiguous cache envelope");

    rejected = false;
    try {
        const ffa::world::AomWorldRoom invalid{.visual_first = 2, .visual_count = 1};
        static_cast<void>(world.visual_triangles(invalid));
    } catch (const std::invalid_argument&) { rejected = true; }
    check(rejected, "rejects a room span that does not belong to the loaded world");

    if (argc == 2) {
        const ffa::world::AomWorldGeometry real_world = ffa::world::AomWorldGeometry::load(argv[1]);
        check(real_world.rooms().size() == static_cast<std::size_t>(real_world.width()) * real_world.height(),
              "loads every room from the supplied real-data cache");
        check(!real_world.visual_triangles().empty() && !real_world.collision_triangles().empty(),
              "loads non-empty real visual and collision geometry");
        std::cout << "real cache: " << real_world.width() << 'x' << real_world.height() << " rooms, "
                  << real_world.visual_triangles().size() << " visual triangles, "
                  << real_world.collision_triangles().size() << " collision triangles\n";
    } else if (argc != 1) {
        std::cerr << "usage: ffa_aom_world_geometry_tests [private-cache]\n";
        return 2;
    }

    std::cout << "aom_world_geometry_tests: " << checks << " checks, " << failures << " failed\n";
    return failures == 0 ? 0 : 1;
}
