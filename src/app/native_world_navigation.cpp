#include "app/native_world_navigation.h"

#include <cmath>

namespace ffa::app {

bool NativeWorldNavigation::is_height_transition(float from, float to, bool descending_goal) {
    if (to <= from + kHeightEpsilon) return descending_goal || from - to <= kStepHeight;
    return to - from <= kStepHeight;
}

std::optional<float> NativeWorldNavigation::floor_for_step(const game::NativePosition& from, float destination_x,
                                                           float destination_z) const {
    const std::optional<float> floor = world_.floor_below(destination_x, destination_z, from.y + kStepHeight);
    if (!floor || !is_height_transition(from.y, *floor)) return std::nullopt;

    // This is AoM's point-stair discriminator in normalized units. A legal height transition is
    // itself the traversable surface; applying the wall segment test as well would make its steep
    // boundary reject the step that owns the elevation change.
    const bool height_transition = std::abs(*floor - from.y) > kHeightEpsilon;
    if (!height_transition && world_.blocked_xz(from.x, from.z, destination_x, destination_z, from.y, kBodyHeight)) {
        return std::nullopt;
    }
    return floor;
}

} // namespace ffa::app
