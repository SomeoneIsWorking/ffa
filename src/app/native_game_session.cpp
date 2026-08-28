#include "app/native_game_session.h"

namespace ffa::app {

NativeGameSession::NativeGameSession(const world::NativeWorldGeometry& world, game::NativePosition start)
    : world_(world), navigation_(world), simulation_(start) {}

std::optional<NativeGameSession> NativeGameSession::spawn(const world::NativeWorldGeometry& world, float x, float z,
                                                          float max_y) {
    const std::optional<float> floor = world.floor_below(x, z, max_y);
    if (!floor) return std::nullopt;
    return NativeGameSession(world, {.x = x, .y = *floor, .z = z});
}

void NativeGameSession::tick(const game::NativeActions& actions) { simulation_.tick(actions, navigation_); }

std::optional<NativeSessionSnapshot> NativeGameSession::snapshot() const {
    const game::NativePlayerState& player            = simulation_.player();
    const std::optional<world::NativeWorldRoom> room = world_.room_coordinates_at(player.position.x, player.position.z);
    if (!room) return std::nullopt;
    return NativeSessionSnapshot{.player = player,
                                 .tick   = simulation_.tick_count(),
                                 .map    = world_.map_index(),
                                 .room_x = room->x,
                                 .room_y = room->y};
}

} // namespace ffa::app
