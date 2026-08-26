#include "world/aom_world_mesh.h"

#include <algorithm>
#include <bit>
#include <cmath>
#include <format>
#include <fstream>
#include <ranges>
#include <vector>

#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr std::size_t kHeaderBytes       = 24;
constexpr std::size_t kFloatsPerVertex   = 10;
constexpr std::size_t kVertexBytes       = kFloatsPerVertex * sizeof(float);
constexpr std::uint32_t kMaximumVertices = 12'000'000;

std::uint32_t read_u32(std::span<const std::uint8_t> bytes, std::size_t offset) {
    const std::uint32_t value =
        static_cast<std::uint32_t>(bytes[offset]) | static_cast<std::uint32_t>(bytes[offset + 1]) << 8 |
        static_cast<std::uint32_t>(bytes[offset + 2]) << 16 | static_cast<std::uint32_t>(bytes[offset + 3]) << 24;
    return value;
}

float read_f32(std::span<const std::uint8_t> bytes, std::size_t offset) {
    return std::bit_cast<float>(read_u32(bytes, offset));
}

} // namespace

bool decode_aom_world_mesh(std::span<const std::uint8_t> bytes, int expected_map, int expected_room_x,
                           int expected_room_y, RoomMesh& mesh, std::string& error) {
    mesh.model_vertices.clear();
    if (bytes.size() < kHeaderBytes || !std::ranges::equal(kAomWorldMeshMagic, bytes.first<8>())) {
        error = "private AoM world mesh has an invalid magic/version";
        return false;
    }
    const std::uint32_t map    = read_u32(bytes, 8);
    const std::uint32_t room_x = read_u32(bytes, 12);
    const std::uint32_t room_y = read_u32(bytes, 16);
    const std::uint32_t count  = read_u32(bytes, 20);
    if (map != static_cast<std::uint32_t>(expected_map)) {
        error = "private AoM world mesh map field does not match its filename";
        return false;
    }
    if (room_x != static_cast<std::uint32_t>(expected_room_x) ||
        room_y != static_cast<std::uint32_t>(expected_room_y)) {
        error = "private AoM world mesh room field does not match its filename";
        return false;
    }
    if (count == 0 || count > kMaximumVertices || count % 3 != 0) {
        error = "private AoM world mesh needs a bounded, non-empty triangle vertex stream";
        return false;
    }
    const std::size_t expected_size = kHeaderBytes + static_cast<std::size_t>(count) * kVertexBytes;
    if (bytes.size() != expected_size) {
        error = "private AoM world mesh size does not match its vertex count";
        return false;
    }

    mesh.model_vertices.resize(count);
    for (std::size_t index = 0; index < count; ++index) {
        const std::size_t at    = kHeaderBytes + index * kVertexBytes;
        ModelVertex& vertex     = mesh.model_vertices[index];
        const std::array fields = {&vertex.x,  &vertex.y, &vertex.z, &vertex.nx, &vertex.ny,
                                   &vertex.nz, &vertex.r, &vertex.g, &vertex.b,  &vertex.shade};
        for (std::size_t field = 0; field < kFloatsPerVertex; ++field) {
            *fields[field] = read_f32(bytes, at + field * sizeof(float));
            if (!std::isfinite(*fields[field])) {
                error = "private AoM world mesh contains a non-finite vertex field";
                mesh.model_vertices.clear();
                return false;
            }
        }
    }
    return true;
}

bool AomWorldMeshLibrary::load(const std::filesystem::path& directory, std::string& error) {
    meshes_.fill(nullptr);
    std::error_code ec;
    if (!std::filesystem::exists(directory, ec)) return true;
    if (!std::filesystem::is_directory(directory, ec)) {
        error = "private AoM world mesh path is not a directory: " + directory.string();
        return false;
    }
    int cache_files = 0;
    for (const auto& entry : std::filesystem::directory_iterator(directory, ec)) {
        if (ec) {
            error = "cannot enumerate private AoM world mesh directory: " + directory.string();
            return false;
        }
        if (entry.path().extension() != ".mesh") continue;
        if (!entry.is_regular_file(ec) || ec) {
            error = "private AoM world mesh entry is not a readable file: " + entry.path().string();
            return false;
        }
        ++cache_files;
    }
    if (ec) {
        error = "cannot enumerate private AoM world mesh directory: " + directory.string();
        return false;
    }

    for (int map = 0; map < kMapCount; ++map) {
        for (int room_y = 0; room_y < kRoomsPerAxis; ++room_y) {
            for (int room_x = 0; room_x < kRoomsPerAxis; ++room_x) {
                const std::filesystem::path path =
                    directory / std::format("{:02x}-{:02d}-{:02d}.mesh", map, room_x, room_y);
                if (!std::filesystem::is_regular_file(path, ec)) continue;
                std::ifstream input(path, std::ios::binary | std::ios::ate);
                if (!input) {
                    error = "cannot open private AoM world mesh: " + path.string();
                    return false;
                }
                const std::streamsize size                  = input.tellg();
                constexpr std::streamsize kMaximumFileBytes = static_cast<std::streamsize>(
                    kHeaderBytes + static_cast<std::size_t>(kMaximumVertices) * kVertexBytes);
                if (size <= 0 || size > kMaximumFileBytes) {
                    error = "invalid private AoM world mesh size: " + path.string();
                    return false;
                }
                input.seekg(0);
                std::vector<std::uint8_t> bytes(static_cast<std::size_t>(size));
                if (!input.read(reinterpret_cast<char*>(bytes.data()), size)) {
                    error = "cannot read private AoM world mesh: " + path.string();
                    return false;
                }
                auto mesh = std::make_shared<RoomMesh>();
                if (!decode_aom_world_mesh(bytes, map, room_x, room_y, *mesh, error)) {
                    error = std::format("{}: {}", path.string(), error);
                    return false;
                }
                const std::size_t index =
                    static_cast<std::size_t>(map * kRoomsPerMap + room_y * kRoomsPerAxis + room_x);
                meshes_[index] = std::move(mesh);
            }
        }
    }
    if (count() != cache_files) {
        error = std::format("private AoM world mesh directory has {} recognized room file(s) of {} .mesh entries; "
                            "remove stale or unrecognized cache files",
                            count(), cache_files);
        meshes_.fill(nullptr);
        return false;
    }
    lucent::info("world", "private AoM visual meshes: {} room(s) loaded from {}", count(), directory.string());
    return true;
}

std::shared_ptr<const RoomMesh> AomWorldMeshLibrary::find(int map, int room_x, int room_y) const {
    if (map < 0 || map >= kMapCount || room_x < 0 || room_x >= kRoomsPerAxis || room_y < 0 || room_y >= kRoomsPerAxis)
        return {};
    const std::size_t index = static_cast<std::size_t>(map * kRoomsPerMap + room_y * kRoomsPerAxis + room_x);
    return meshes_[index];
}

std::optional<float> sample_aom_world_height(const RoomMesh& mesh, float x, float z) {
    std::optional<float> highest;
    constexpr float kBarycentricTolerance = -1.0e-5f;
    for (std::size_t index = 0; index + 2 < mesh.model_vertices.size(); index += 3) {
        const ModelVertex& a    = mesh.model_vertices[index];
        const ModelVertex& b    = mesh.model_vertices[index + 1];
        const ModelVertex& c    = mesh.model_vertices[index + 2];
        const float denominator = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z);
        if (std::abs(denominator) < 1.0e-7f) continue;
        const float wa = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / denominator;
        const float wb = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / denominator;
        const float wc = 1.0f - wa - wb;
        if (wa < kBarycentricTolerance || wb < kBarycentricTolerance || wc < kBarycentricTolerance) continue;
        const float y = wa * a.y + wb * b.y + wc * c.y;
        if (!highest || y > *highest) highest = y;
    }
    return highest;
}

std::optional<float> AomWorldMeshLibrary::height_at(int map, int room_x, int room_y, float x, float z) const {
    const auto mesh = find(map, room_x, room_y);
    return mesh ? sample_aom_world_height(*mesh, x, z) : std::nullopt;
}

int AomWorldMeshLibrary::count() const {
    return static_cast<int>(std::ranges::count_if(meshes_, [](const auto& mesh) { return mesh != nullptr; }));
}

} // namespace ffa::world
