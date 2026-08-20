#pragma once

#include "render/camera_rig.h"
#include "render/diorama.h"

namespace ffa::app {

// Live presentation settings owned by the app shell. RmlUi binds directly to these values and the
// renderer reads the same instance every frame, so there is no second configuration copy to drift.
struct ControlState {
    bool dx_colours       = true;
    int camera_mode       = static_cast<int>(render::CameraMode::kRoom);
    float camera_yaw      = 0.0f;
    float camera_pitch    = 0.0f;
    float camera_distance = 0.0f;
    render::Look look{};
    render::Grade grade{};
};

} // namespace ffa::app
