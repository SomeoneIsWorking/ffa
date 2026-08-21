#include "render/lighting.h"

#include <algorithm>
#include <cmath>

#include "render/projection.h"

namespace ffa::render {

LightingFrame make_lighting_frame(const Camera& camera, float aspect) {
    // A high north-eastern key separates top, west, and south faces without turning the palette
    // art into a spotlight. These angles define both Lambert shading and the actual shadow camera,
    // so a shadow can never point somewhere the visible light did not come from.
    constexpr float kLightYaw      = 41.6335f;
    constexpr float kLightPitch    = 53.3008f;
    constexpr float kLightDistance = 48.0f;
    constexpr float kShadowPadding = 8.0f;

    Camera light_camera;
    light_camera.target_x      = camera.target_x;
    light_camera.target_y      = 0.0f;
    light_camera.target_z      = camera.target_z;
    light_camera.yaw_degrees   = kLightYaw;
    light_camera.pitch_degrees = kLightPitch;
    light_camera.distance      = kLightDistance;

    const CameraBasis basis = camera_basis(light_camera);
    LightingFrame frame;
    frame.direction[0] = basis.eye[0] - light_camera.target_x;
    frame.direction[1] = basis.eye[1] - light_camera.target_y;
    frame.direction[2] = basis.eye[2] - light_camera.target_z;
    const float length = std::sqrt(frame.direction[0] * frame.direction[0] + frame.direction[1] * frame.direction[1] +
                                   frame.direction[2] * frame.direction[2]);
    for (float& component : frame.direction) component /= length;

    float view[16];
    float projection[16];
    make_view_matrix(basis, view);
    const float camera_half_height =
        camera.distance > 0.0f ? camera.distance * std::tan(camera.fov_degrees * 3.14159265f / 360.0f) : 6.0f;
    const float half_span = std::max(camera_half_height, camera_half_height * aspect) + kShadowPadding;
    make_orthographic_matrix(half_span, half_span, 1.0f, 96.0f, projection);
    multiply_matrices(projection, view, frame.shadow_view_projection);
    return frame;
}

} // namespace ffa::render
