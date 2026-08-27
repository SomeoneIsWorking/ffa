#include "world/aom_world_geometry.h"

#include <array>
#include <bit>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string_view>
#include <vector>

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
    append_integer<std::uint32_t>(data, 2); // collision triangles
    for (std::uint8_t value = 0; value < 32; ++value) data.push_back(value);
    append_integer<std::uint16_t>(data, 0); // room x
    append_integer<std::uint16_t>(data, 0); // room y
    append_integer<std::uint16_t>(data, 0); // reserved
    append_integer<std::uint16_t>(data, 0); // reserved
    append_integer<std::uint32_t>(data, 0); // visual first
    append_integer<std::uint32_t>(data, 1); // visual count
    append_integer<std::uint32_t>(data, 0); // collision first
    append_integer<std::uint32_t>(data, 2); // collision count
    append_point(data, 0.0f, 0.0f, 0.0f);
    append_point(data, 1.0f, 0.0f, 0.0f);
    append_point(data, 0.0f, 0.0f, 1.0f);
    append_point(data, 0.0f, 2.0f, 0.0f);
    append_point(data, 1.0f, 3.0f, 0.0f);
    append_point(data, 0.0f, 2.0f, 1.0f);
    append_integer<std::uint32_t>(data, 7);
    append_point(data, 0.0f, 9.0f, 0.0f);
    append_point(data, 1.0f, 9.0f, 0.0f);
    append_point(data, 0.0f, 9.0f, 1.0f);
    append_integer<std::uint32_t>(data, 8); // not a floor mask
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
    check(world.rooms().size() == 1 && world.visual_triangles().size() == 1 && world.collision_triangles().size() == 2,
          "preserves exact room and triangle denominators");
    check(world.source_sha256()[31] == 31, "preserves the source archive identity");
    check(world.room_at(0.5f, 0.5f) != nullptr && world.room_at(10.0f, 0.5f) == nullptr,
          "maps X/Z positions to bounded room ownership");
    const std::vector<float> floors = world.floor_candidates(0.25f, 0.25f);
    check(floors.size() == 1 && floors[0] == 2.25f, "interpolates the floor triangle and ignores non-floor masks");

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
