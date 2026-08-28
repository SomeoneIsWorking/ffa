// Native FFA gameplay state for the 3D remake.
//
// This subsystem reproduces FFA rules without reading guest WRAM. A navigation adapter answers only
// whether a proposed step has a valid destination floor; it never owns input priority, facing, or
// movement cadence. Imported geometry itself returns candidates and does not choose gameplay policy.
#pragma once

#include <cstdint>
#include <optional>

#include "world/voxel_scale.h"

namespace ffa::game {

struct NativePosition {
    float x = 0.0f;
    float y = 0.0f;
    float z = 0.0f;

    bool operator==(const NativePosition&) const = default;
};

enum class NativeFacing : std::uint8_t { kEast, kWest, kNorth, kSouth };

struct NativeActions {
    bool right = false;
    bool left  = false;
    bool up    = false;
    bool down  = false;
};

struct NativePlayerState {
    NativePosition position;
    NativeFacing facing = NativeFacing::kSouth;
    bool walking        = false;
};

class NativeNavigationSurface {
  public:
    virtual ~NativeNavigationSurface()                                     = default;
    virtual std::optional<float> floor_for_step(const NativePosition& from, float destination_x,
                                                float destination_z) const = 0;
};

class NativeSimulation {
  public:
    // A player speed byte of $01 advances one guest pixel per logic tick in the FFA oracle. One
    // metatile is 16 pixels and one world-plan unit, so the native step is exactly 1/16 unit.
    static constexpr float kPlayerStep = world::kWorldVoxelSize;

    explicit NativeSimulation(NativePosition start = {});

    void tick(const NativeActions& actions, const NativeNavigationSurface& navigation);

    const NativePlayerState& player() const { return player_; }
    std::uint64_t tick_count() const { return tick_count_; }

  private:
    NativePlayerState player_;
    std::uint64_t tick_count_ = 0;
};

} // namespace ffa::game
