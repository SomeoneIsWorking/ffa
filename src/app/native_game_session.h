// One authoritative native play session for the 3D FFA remake.
#pragma once

#include <cstdint>
#include <optional>

#include "app/native_world_navigation.h"
#include "game/native_simulation.h"
#include "world/native_world_geometry.h"

namespace ffa::app {

struct NativeSessionSnapshot {
    game::NativePlayerState player;
    std::uint64_t tick   = 0;
    std::uint32_t map    = 0;
    std::uint16_t room_x = 0;
    std::uint16_t room_y = 0;
};

class NativeGameSession {
  public:
    NativeGameSession(const world::NativeWorldGeometry& world, game::NativePosition start);

    // Resolves an authored spawn against the highest floor no higher than max_y. Absence is a
    // rejected spawn, never a silent placement at zero.
    static std::optional<NativeGameSession> spawn(const world::NativeWorldGeometry& world, float x, float z,
                                                  float max_y);

    void tick(const game::NativeActions& actions);
    std::optional<NativeSessionSnapshot> snapshot() const;

  private:
    const world::NativeWorldGeometry& world_;
    NativeWorldNavigation navigation_;
    game::NativeSimulation simulation_;
};

} // namespace ffa::app
