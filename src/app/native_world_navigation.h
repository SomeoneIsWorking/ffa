// Adapts exact AoM collision queries to one FFA native movement step.
#pragma once

#include <optional>

#include "game/native_simulation.h"
#include "world/native_world_geometry.h"

namespace ffa::app {

class NativeWorldNavigation final : public game::NativeNavigationSurface {
  public:
    // AoM's established character collision dimensions normalized by 30 units per FFA cell.
    static constexpr float kStepHeight    = 1.0f;
    static constexpr float kBodyHeight    = 1.0f;
    static constexpr float kHeightEpsilon = 0.01f / 30.0f;

    explicit NativeWorldNavigation(const world::NativeWorldGeometry& world) : world_(world) {}

    std::optional<float> floor_for_step(const game::NativePosition& from, float destination_x,
                                        float destination_z) const override;

    static bool is_height_transition(float from, float to, bool descending_goal = false);

  private:
    const world::NativeWorldGeometry& world_;
};

} // namespace ffa::app
