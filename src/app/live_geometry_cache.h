// Retains the immutable room mesh between live diorama frames.
//
// Room geometry changes only when its authored inputs change. Camera motion and characters do not
// belong to that lifetime: rebuilding and uploading 100,000+ terrain vertices for either one made
// the live view spend most of every frame recreating the same room.
#pragma once

#include <cstdint>
#include <memory>
#include <span>
#include <vector>

#include "game/state.h"
#include "world/diorama_mesh.h"

namespace ffa::app {

class LiveGeometryCache {
  public:
    using Mesh = std::shared_ptr<const world::RoomMesh>;

    Mesh find(const game::Room& room, std::span<const world::CellArt> art, std::span<const std::uint8_t> tile_atlas,
              std::span<const float> palette_rgb, float ambient_occlusion) const;
    void store(Mesh mesh, const game::Room& room, std::span<const world::CellArt> art,
               std::span<const std::uint8_t> tile_atlas, std::span<const float> palette_rgb, float ambient_occlusion);
    void clear();

  private:
    bool matches(const game::Room& room, std::span<const world::CellArt> art, std::span<const std::uint8_t> tile_atlas,
                 std::span<const float> palette_rgb, float ambient_occlusion) const;

    Mesh mesh_;
    std::uint8_t map_ = 0, room_x_ = 0, room_y_ = 0;
    std::array<std::uint8_t, game::kRoomW * game::kRoomH> room_tiles_{};
    std::vector<world::CellArt> art_;
    std::vector<std::uint8_t> tile_atlas_;
    std::vector<float> palette_rgb_;
    float ambient_occlusion_ = 0.0f;
};

} // namespace ffa::app
