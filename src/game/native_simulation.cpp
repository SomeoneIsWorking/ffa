#include "game/native_simulation.h"

namespace ffa::game {

NativeSimulation::NativeSimulation(NativePosition start) { player_.position = start; }

void NativeSimulation::tick(const NativeActions& actions, const NativeNavigationSurface& navigation) {
    ++tick_count_;
    player_.walking = false;

    float destination_x = player_.position.x;
    float destination_z = player_.position.z;
    bool moving         = true;

    // FFA's gameStateNormal checks these bits in this exact order at bank01:$4a38-$4a47. It never
    // normalizes a diagonal: the first held direction wins, which is observable as game feel.
    if (actions.right) {
        player_.facing = NativeFacing::kEast;
        destination_x += kPlayerStep;
    } else if (actions.left) {
        player_.facing = NativeFacing::kWest;
        destination_x -= kPlayerStep;
    } else if (actions.up) {
        player_.facing = NativeFacing::kNorth;
        destination_z -= kPlayerStep;
    } else if (actions.down) {
        player_.facing = NativeFacing::kSouth;
        destination_z += kPlayerStep;
    } else {
        moving = false;
    }

    if (!moving) return;
    const std::optional<float> floor = navigation.floor_for_step(player_.position, destination_x, destination_z);
    if (!floor) return;
    player_.position = {.x = destination_x, .y = *floor, .z = destination_z};
    player_.walking  = true;
}

} // namespace ffa::game
