#include "app/connected_world.h"

#include <algorithm>

#include "app/rom_room_scene.h"
#include "lucent/log.h"

namespace ffa::app {

RoomBounds connected_room_bounds(int map_width, int map_height, int active_rx, int active_ry) {
    RoomBounds bounds;
    bounds.min_x = std::max(0, active_rx - kWorldStreamRadius);
    bounds.max_x = std::min(map_width - 1, active_rx + kWorldStreamRadius);
    bounds.min_y = std::max(0, active_ry - kWorldStreamRadius);
    bounds.max_y = std::min(map_height - 1, active_ry + kWorldStreamRadius);
    return bounds;
}

bool room_is_in_map(const world::RomData& rom, int map, int room_x, int room_y) {
    if (map < 0 || map >= world::kMapCount) return false;
    const world::MapRooms& rooms = rom.rooms(map);
    return rooms.valid && room_x >= 0 && room_x < rooms.width && room_y >= 0 && room_y < rooms.height;
}

std::vector<render::WorldChunk> build_connected_world(const world::RomData& rom, std::span<const std::uint8_t> dx_image,
                                                      const world::RoomSceneLibrary& rooms,
                                                      const world::VoxLibrary& models, const render::Look& look,
                                                      int map, int active_rx, int active_ry,
                                                      const std::shared_ptr<const world::RoomMesh>& active_mesh,
                                                      std::span<const std::uint8_t> active_atlas,
                                                      std::span<const float> active_palette, std::string& error) {
    std::vector<render::WorldChunk> chunks;
    if (!active_mesh) {
        error = "connected world has no active-room mesh";
        return chunks;
    }

    if (!room_is_in_map(rom, map, active_rx, active_ry)) {
        error = "connected world received a coordinate outside the decoded map tables";
        return chunks;
    }
    const world::MapRooms& map_rooms = rom.rooms(map);

    const RoomBounds bounds = connected_room_bounds(map_rooms.width, map_rooms.height, active_rx, active_ry);
    const int expected      = bounds.count();
    chunks.reserve(static_cast<std::size_t>(expected));

    for (int ry = bounds.min_y; ry <= bounds.max_y; ++ry) {
        for (int rx = bounds.min_x; rx <= bounds.max_x; ++rx) {
            render::WorldChunk chunk;
            chunk.origin_x = static_cast<float>(rx * world::kRoomW);
            chunk.origin_z = static_cast<float>(ry * world::kRoomH);
            if (rx == active_rx && ry == active_ry) {
                chunk.mesh = active_mesh;
                chunk.tile_atlas.assign(active_atlas.begin(), active_atlas.end());
                chunk.palette_rgb.assign(active_palette.begin(), active_palette.end());
            } else {
                std::string room_error;
                RomRoomScene neighbor =
                    build_rom_room_scene(rom, dx_image, map, rx, ry, rooms, models, look, room_error);
                if (!neighbor.mesh) {
                    error = "neighbor room (" + std::to_string(rx) + "," + std::to_string(ry) +
                            ") failed to decode: " + room_error;
                    return {};
                }
                chunk.mesh        = std::move(neighbor.mesh);
                chunk.tile_atlas  = std::move(neighbor.tile_atlas);
                chunk.palette_rgb = std::move(neighbor.palette_rgb);
            }
            chunks.push_back(std::move(chunk));
        }
    }

    lucent::info("render", "connected map ${:02x}: streamed {} of {} visible room chunk(s) around ({},{})", map,
                 chunks.size(), expected, active_rx, active_ry);
    return chunks;
}

} // namespace ffa::app
