// Camera pose and its resolved view-space basis.
#pragma once

#include "world/diorama_mesh.h"

namespace ffa::render {

// A camera POSE, and nothing else: it knows where it is and what it looks at, and nothing about
// the game. Turning live state into one of these is render/camera_rig.h's job.
struct Camera {
    float pitch_degrees = 52.0f;
    float yaw_degrees   = 0.0f;
    float distance      = 15.4f;
    float fov_degrees   = 40.0f;
    float target_x      = world::kRoomW * 0.5f;
    float target_y      = 0.0f;
    float target_z      = world::kRoomH * 0.5f;

    bool first_person() const { return distance < 0.001f; }
};

// The pose resolved into vectors. Character billboards use right/up as their screen axes; terrain
// and the view matrix consume the same basis, so a camera pose has one authoritative resolution.
struct CameraBasis {
    float eye[3];
    float forward[3];
    float right[3];
    float up[3];
};

CameraBasis camera_basis(const Camera& camera);

} // namespace ffa::render
