// Optional private AoM/Vita visual geometry, generated from the player's own assets.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <memory>
#include <optional>
#include <span>
#include <string>

#include "world/diorama_mesh.h"

namespace ffa::world {

inline constexpr std::array<std::uint8_t, 8> kAomWorldMeshMagic = {'F', 'F', 'A', 'O', 'M', 'M', '2', 0};

bool decode_aom_world_mesh(std::span<const std::uint8_t> bytes, int expected_map, int expected_room_x,
                           int expected_room_y, RoomMesh& mesh, std::string& error);
std::optional<float> sample_aom_world_height(const RoomMesh& mesh, float x, float z);

class AomWorldMeshLibrary {
  public:
    // A missing directory is the normal no-AoM fallback. A present malformed cache is refused.
    bool load(const std::filesystem::path& directory, std::string& error);
    std::shared_ptr<const RoomMesh> find(int map, int room_x, int room_y) const;
    std::optional<float> height_at(int map, int room_x, int room_y, float x, float z) const;
    int count() const;

  private:
    static constexpr int kRoomsPerAxis = 16;
    static constexpr int kRoomsPerMap  = kRoomsPerAxis * kRoomsPerAxis;
    std::array<std::shared_ptr<const RoomMesh>, kMapCount * kRoomsPerMap> meshes_{};
};

} // namespace ffa::world
