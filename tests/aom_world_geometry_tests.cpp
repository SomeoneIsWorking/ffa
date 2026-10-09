#include "world/aom_world_geometry.h"

#include <array>
#include <bit>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <optional>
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

// AoM interior maps are sparse: a 2x1 grid holding only room (1,0), one floor triangle.
std::vector<std::uint8_t> sparse_cache_bytes(std::uint32_t rooms) {
    std::vector<std::uint8_t> data{'F', 'F', 'A', 'A', 'O', 'M', '3', 'D'};
    append_integer<std::uint32_t>(data, 1); // version
    append_integer<std::uint32_t>(data, 2); // map
    append_integer<std::uint32_t>(data, 2); // width
    append_integer<std::uint32_t>(data, 1); // height
    append_integer<std::uint32_t>(data, rooms);
    append_integer<std::uint32_t>(data, 0);     // visual triangles
    append_integer<std::uint32_t>(data, rooms); // collision triangles
    for (std::uint8_t value = 0; value < 32; ++value) data.push_back(value);
    for (std::uint32_t room = 0; room < rooms; ++room) {
        append_integer<std::uint16_t>(data, static_cast<std::uint16_t>(1 - room)); // room x
        append_integer<std::uint16_t>(data, 0);                                    // room y
        append_integer<std::uint16_t>(data, 0);
        append_integer<std::uint16_t>(data, 0);
        append_integer<std::uint32_t>(data, 0);
        append_integer<std::uint32_t>(data, 0);
        append_integer<std::uint32_t>(data, room);
        append_integer<std::uint32_t>(data, 1);
    }
    for (std::uint32_t room = 0; room < rooms; ++room) {
        const float x = room == 0 ? 10.0f : 0.0f;
        append_point(data, x, 1.0f, 0.0f);
        append_point(data, x + 1.0f, 1.0f, 0.0f);
        append_point(data, x, 1.0f, 1.0f);
        append_integer<std::uint32_t>(data, 1);
    }
    return data;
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

struct BoundaryCrossing {
    float start_x             = 0.0f;
    float start_z             = 0.0f;
    float end_x               = 0.0f;
    float end_y               = 0.0f;
    float end_z               = 0.0f;
    std::uint16_t from_room_x = 0;
    std::uint16_t from_room_y = 0;
    std::uint16_t to_room_x   = 0;
    std::uint16_t to_room_y   = 0;
};

std::optional<BoundaryCrossing> find_boundary_crossing(const ffa::world::AomWorldGeometry& world) {
    constexpr float kInset = ffa::game::NativeSimulation::kPlayerStep * 2.0f;
    float max_y            = std::numeric_limits<float>::lowest();
    for (const ffa::world::AomCollisionTriangle& triangle : world.collision_triangles()) {
        for (const ffa::world::AomWorldPoint& point : triangle.points) max_y = std::max(max_y, point.y);
    }
    if (max_y == std::numeric_limits<float>::lowest()) return std::nullopt;

    const auto try_path = [&](float start_x, float start_z, const ffa::game::NativeActions& actions,
                              std::uint16_t expected_x, std::uint16_t expected_y) -> std::optional<BoundaryCrossing> {
        std::optional<ffa::app::NativeGameSession> session =
            ffa::app::NativeGameSession::spawn(world, start_x, start_z, max_y);
        if (!session) return std::nullopt;
        const ffa::app::NativeSessionSnapshot before = *session->snapshot();
        for (int tick = 0; tick < 4; ++tick) session->tick(actions);
        const std::optional<ffa::app::NativeSessionSnapshot> after = session->snapshot();
        if (!after || after->room_x != expected_x || after->room_y != expected_y) return std::nullopt;
        return BoundaryCrossing{start_x,
                                start_z,
                                after->player.position.x,
                                after->player.position.y,
                                after->player.position.z,
                                before.room_x,
                                before.room_y,
                                after->room_x,
                                after->room_y};
    };

    for (std::uint32_t room_x = 2; room_x + 1 < world.width(); ++room_x) {
        const float boundary_x = room_x * ffa::world::AomWorldGeometry::kRoomWidth;
        for (float z = ffa::world::AomWorldGeometry::kRoomDepth + kInset;
             z < (world.height() - 1) * ffa::world::AomWorldGeometry::kRoomDepth; z += kInset) {
            if (auto crossing = try_path(boundary_x - kInset, z, {.right = true}, static_cast<std::uint16_t>(room_x),
                                         static_cast<std::uint16_t>(z / ffa::world::AomWorldGeometry::kRoomDepth))) {
                return crossing;
            }
        }
    }
    for (std::uint32_t room_y = 2; room_y + 1 < world.height(); ++room_y) {
        const float boundary_z = room_y * ffa::world::AomWorldGeometry::kRoomDepth;
        for (float x = ffa::world::AomWorldGeometry::kRoomWidth + kInset;
             x < (world.width() - 1) * ffa::world::AomWorldGeometry::kRoomWidth; x += kInset) {
            if (auto crossing = try_path(x, boundary_z - kInset, {.down = true},
                                         static_cast<std::uint16_t>(x / ffa::world::AomWorldGeometry::kRoomWidth),
                                         static_cast<std::uint16_t>(room_y))) {
                return crossing;
            }
        }
    }
    return std::nullopt;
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

    const std::filesystem::path sparse_path = root / "aom-world-sparse.bin";
    write_file(sparse_path, sparse_cache_bytes(1));
    const ffa::world::AomWorldGeometry sparse = ffa::world::AomWorldGeometry::load(sparse_path);
    check(sparse.width() == 2 && sparse.rooms().size() == 1 && sparse.room_at(10.5f, 0.5f) != nullptr &&
              sparse.room_at(0.5f, 0.5f) == nullptr,
          "loads a sparse grid and owns only its present room");
    check(sparse.floor_candidates(10.25f, 0.25f).size() == 1, "a sparse room keeps its collision");
    for (const std::uint32_t rooms : {0U, 3U}) {
        write_file(sparse_path, sparse_cache_bytes(rooms));
        rejected = false;
        try {
            static_cast<void>(ffa::world::AomWorldGeometry::load(sparse_path));
        } catch (const std::runtime_error&) { rejected = true; }
        check(rejected, "rejects an empty room table and one larger than its grid");
    }

    rejected = false;
    try {
        const ffa::world::AomWorldRoom invalid{.visual_first = 2, .visual_count = 1};
        static_cast<void>(world.visual_triangles(invalid));
    } catch (const std::invalid_argument&) { rejected = true; }
    check(rejected, "rejects a room span that does not belong to the loaded world");

    if (argc == 2) {
        const ffa::world::AomWorldGeometry real_world = ffa::world::AomWorldGeometry::load(argv[1]);
        check(!real_world.rooms().empty() &&
                  real_world.rooms().size() <= static_cast<std::size_t>(real_world.width()) * real_world.height(),
              "loads the rooms of the supplied real-data cache");
        check(!real_world.collision_triangles().empty(), "loads non-empty real collision geometry");
        const std::optional<BoundaryCrossing> crossing = find_boundary_crossing(real_world);
        check(crossing.has_value(), "native session crosses at least one authored real-world room boundary");
        std::cout << "real cache: " << real_world.width() << 'x' << real_world.height() << " rooms, "
                  << real_world.visual_triangles().size() << " visual triangles, "
                  << real_world.collision_triangles().size() << " collision triangles\n";
        if (crossing) {
            std::cout << "real boundary crossing: (" << crossing->start_x << ", " << crossing->start_z << ") room ("
                      << crossing->from_room_x << ", " << crossing->from_room_y << ") -> (" << crossing->end_x << ", "
                      << crossing->end_y << ", " << crossing->end_z << ") room (" << crossing->to_room_x << ", "
                      << crossing->to_room_y << ")\n";
        }
    } else if (argc != 1) {
        std::cerr << "usage: ffa_aom_world_geometry_tests [private-cache]\n";
        return 2;
    }

    std::cout << "aom_world_geometry_tests: " << checks << " checks, " << failures << " failed\n";
    return failures == 0 ? 0 : 1;
}
