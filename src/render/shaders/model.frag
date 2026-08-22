#version 450
#extension GL_GOOGLE_include_directive : require
#include "shadow_sample.glsl"

layout(location = 0) in vec3 v_colour;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in float v_shade;
layout(location = 3) in float v_depth;
layout(location = 4) in float v_fog;
layout(location = 5) in vec4 v_shadow_pos;
layout(location = 6) in float v_shadow_strength;
layout(location = 7) in float v_light_strength;
layout(location = 8) in vec3 v_light_dir;

layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D shadow_depth;

void main() {
    vec3 N = normalize(v_normal);
    vec3 L = normalize(v_light_dir);
    float NdotL = max(dot(N, L), 0.0);

    float shadow_bias = mix(0.0035, 0.0008, NdotL);
    float visibility = v_shadow_strength > 0.0
        ? shadow_visibility(shadow_depth, v_shadow_pos, shadow_bias)
        : 1.0;

    vec3 sun_color = vec3(1.12, 1.04, 0.94);
    vec3 sky_color = vec3(0.52, 0.58, 0.70);
    vec3 ground_color = vec3(0.36, 0.38, 0.34);

    vec3 ambient = mix(ground_color, sky_color, clamp(N.y * 0.5 + 0.5, 0.0, 1.0));
    float shadow_factor = mix(1.0, visibility, v_shadow_strength * 0.85);
    vec3 direct = sun_color * (NdotL * 0.85 + 0.15 * max(N.y, 0.0)) * shadow_factor;

    vec3 lighting = mix(vec3(1.0), (ambient * 0.60 + direct) * v_shade, v_light_strength);
    vec3 lit = v_colour * lighting;

    float fog = clamp((v_depth - 13.0) * 0.030, 0.0, 0.40) * v_fog;
    vec3 fog_color = vec3(0.30, 0.33, 0.46);
    out_colour = vec4(mix(lit, fog_color, fog), 1.0);
}
