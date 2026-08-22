#include "world/actor_terrain.h"

namespace ffa::world {

bool actor_is_on_vine(int foot_x, int foot_y, std::span<const std::uint8_t> room_tiles,
                      std::span<const Metatile> metatiles) {
    constexpr std::uint16_t kVineAttribute = 0x0800;
    if (room_tiles.size() < kRoomW * kRoomH || foot_x < 0 || foot_y < 8) return false;

    const int half_x = foot_x >> 3;
    const int half_y = (foot_y >> 3) - 1;
    const int cell_x = half_x >> 1;
    const int cell_y = half_y >> 1;
    if (cell_x < 0 || cell_x >= kRoomW || cell_y < 0 || cell_y >= kRoomH) return false;

    const std::uint8_t metatile = room_tiles[static_cast<std::size_t>(cell_y * kRoomW + cell_x)];
    return metatile < metatiles.size() && (metatiles[metatile].word() & kVineAttribute) != 0;
}

} // namespace ffa::world
