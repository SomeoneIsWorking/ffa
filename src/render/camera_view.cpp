#include "render/camera_view.h"

#include <cmath>

namespace ffa::render {

CameraBasis camera_basis(const Camera& camera) {
    constexpr float kPi = 3.14159265f;
    const float pitch   = camera.pitch_degrees * kPi / 180.0f;
    const float yaw     = camera.yaw_degrees * kPi / 180.0f;
    CameraBasis basis{};

    // Direction from the target to the eye. Distance zero is first person: the eye is the target
    // and the same pitch/yaw describe its viewing direction.
    const float orbit[3] = {std::cos(pitch) * std::sin(yaw), std::sin(pitch), std::cos(pitch) * std::cos(yaw)};
    basis.eye[0]         = camera.target_x + orbit[0] * camera.distance;
    basis.eye[1]         = camera.target_y + orbit[1] * camera.distance;
    basis.eye[2]         = camera.target_z + orbit[2] * camera.distance;
    for (int axis = 0; axis < 3; ++axis) basis.forward[axis] = -orbit[axis];

    // Resolve right from yaw alone. A forward cross world-up degenerates when looking straight
    // down; yaw-derived right stays finite at every pitch and keeps north at the top in that view.
    basis.right[0] = std::cos(yaw);
    basis.right[1] = 0.0f;
    basis.right[2] = -std::sin(yaw);
    basis.up[0]    = basis.right[1] * basis.forward[2] - basis.right[2] * basis.forward[1];
    basis.up[1]    = basis.right[2] * basis.forward[0] - basis.right[0] * basis.forward[2];
    basis.up[2]    = basis.right[0] * basis.forward[1] - basis.right[1] * basis.forward[0];
    return basis;
}

} // namespace ffa::render
