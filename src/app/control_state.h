#pragma once

#include "game/state.h"
#include "render/camera_rig.h"
#include "render/diorama.h"

namespace ffa::app {

// The diorama status readout, copied from the semantic state snapshot every presented frame. These
// are the same WRAM symbols the state view binds — a port-native presentation of live game state,
// not a reconstruction of the ROM's own status-window pixels.
struct StatusHud {
    int hp = 0, max_hp = 0;
    int mana = 0, max_mana = 0;
    int level   = 0;
    int stamina = 0, power = 0, wisdom = 0;

    StatusHud() = default;
    // One semantic copy: the snapshot's player stats ARE the readout's values.
    explicit StatusHud(const game::PlayerStats& stats)
        : hp(stats.hp), max_hp(stats.max_hp), mana(stats.mana), max_mana(stats.max_mana), level(stats.level),
          stamina(stats.stamina), power(stats.power), wisdom(stats.wisdom) {}
};

// Live presentation settings owned by the app shell. RmlUi binds directly to these values and the
// renderer reads the same instance every frame, so there is no second configuration copy to drift.
struct ControlState {
    StatusHud hud{};
    bool dx_colours       = true;
    int camera_mode       = static_cast<int>(render::CameraMode::kRoom);
    float camera_yaw      = 0.0f;
    float camera_pitch    = 0.0f;
    float camera_distance = 0.0f;
    render::Look look{};
    render::Grade grade{};
};

} // namespace ffa::app
