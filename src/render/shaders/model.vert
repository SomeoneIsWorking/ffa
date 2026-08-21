#version 450
// Hand-woven voxel models. The only pass with no texture at all: a .vox file carries its own
// palette, so the colour is already in the vertex and there is nothing to sample.
layout(location = 0) in vec3 in_pos;
layout(location = 1) in vec3 in_normal;
layout(location = 2) in vec3 in_colour;
layout(location = 3) in float in_shade;

layout(location = 0) out vec3 v_colour;
layout(location = 1) out float v_light;
layout(location = 2) out float v_depth;
layout(location = 3) out float v_fog;
layout(location = 4) out vec4 v_shadow_pos;
layout(location = 5) out float v_shadow_bias;
layout(location = 6) out float v_shadow_strength;

layout(set = 1, binding = 0) uniform Uniforms {
    mat4 view_proj;
    vec4 light_dir;
    vec4 look;          // x: directional, y: fog, z: cast-shadow strength
    vec4 camera_right;  // unused by voxel models; kept ABI-identical to the terrain pass
    mat4 shadow_view_proj;
} u;

void main() {
    vec4 clip = u.view_proj * vec4(in_pos, 1.0);
    gl_Position = clip;
    float lambert = max(dot(normalize(in_normal), normalize(u.light_dir.xyz)), 0.0);
    v_colour = in_colour;
    v_light = in_shade * mix(1.0, 0.55 + 0.45 * lambert, u.look.x);
    v_depth = clip.w;
    v_fog = u.look.y;
    v_shadow_pos = u.shadow_view_proj * vec4(in_pos, 1.0);
    v_shadow_bias = mix(0.0030, 0.0007, lambert);
    v_shadow_strength = u.look.z;
}
