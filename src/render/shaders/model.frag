#version 450
#extension GL_GOOGLE_include_directive : require
#include "shadow_sample.glsl"
layout(location = 0) in vec3 v_colour;
layout(location = 1) in float v_light;
layout(location = 2) in float v_depth;
layout(location = 3) in float v_fog;
layout(location = 4) in vec4 v_shadow_pos;
layout(location = 5) in float v_shadow_bias;
layout(location = 6) in float v_shadow_strength;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D shadow_depth;

void main() {
    // The same aerial perspective the terrain gets, so a woven model sits in the same room as the
    // game's own pixels rather than floating in front of them.
    float fog = clamp((v_depth - 13.0) * 0.030, 0.0, 0.40) * v_fog;
    float visibility = v_shadow_strength > 0.0
        ? shadow_visibility(shadow_depth, v_shadow_pos, v_shadow_bias)
        : 1.0;
    float cast_shadow = (1.0 - visibility) * 0.42 * v_shadow_strength;
    vec3 lit = v_colour * v_light * (1.0 - cast_shadow);
    out_colour = vec4(mix(lit, vec3(0.30, 0.33, 0.46), fog), 1.0);
}
