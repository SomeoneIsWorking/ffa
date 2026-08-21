// Composes the active live room and its ROM-backed neighbors into one map-space render set.
#pragma once

#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <vector>

#include "render/diorama.h"
#include "world/rom_data.h"
#include "world/room_scenes.h"
#include "world/vox_model.h"

namespace ffa::app {

// Radius two covers the widest shipping camera frustum around a room boundary. This is a streaming
// window, not a screen boundary: crossing a room changes which distant ring is resident, while the
// player, camera, and adjoining geometry remain in one coordinate system.
inline constexpr int kWorldStreamRadius = 2;

struct RoomBounds {
    int min_x = 0, max_x = -1;
    int min_y = 0, max_y = -1;

    int count() const { return (max_x - min_x + 1) * (max_y - min_y + 1); }
};

RoomBounds connected_room_bounds(int map_width, int map_height, int active_rx, int active_ry);
bool room_is_in_map(const world::RomData& rom, int map, int room_x, int room_y);

std::vector<render::WorldChunk> build_connected_world(const world::RomData& rom, std::span<const std::uint8_t> dx_image,
                                                      const world::RoomSceneLibrary& rooms,
                                                      const world::VoxLibrary& models, const render::Look& look,
                                                      int map, int active_rx, int active_ry,
                                                      const std::shared_ptr<const world::RoomMesh>& active_mesh,
                                                      std::span<const std::uint8_t> active_atlas,
                                                      std::span<const float> active_palette, std::string& error);

} // namespace ffa::app
