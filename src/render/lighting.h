// One authoritative directional-light frame shared by face shading and the shadow pass.
#pragma once

#include "render/camera_view.h"

namespace ffa::render {

struct LightingFrame {
    float direction[3]{}; // surface-to-light, normalized
    float shadow_view_projection[16]{};
};

LightingFrame make_lighting_frame(const Camera& camera, float aspect);

} // namespace ffa::render
