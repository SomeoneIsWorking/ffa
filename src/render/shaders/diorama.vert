#version 450
// Terrain vertex stage. Colour is NOT baked in: a top face samples a colour-index atlas of the
// game's own tile artwork and looks the real colour up in the palette table, so what lands on the
// geometry is the game's art rather than an average of it.
layout(location = 0) in vec3 in_pos;
layout(location = 1) in vec3 in_normal;
layout(location = 2) in vec2 in_uv;
layout(location = 3) in float in_palette;
layout(location = 4) in float in_shade;
layout(location = 5) in float in_side;

layout(location = 0) out vec2 v_uv;
layout(location = 1) out float v_palette;
layout(location = 2) out float v_light;
layout(location = 3) out float v_depth;
layout(location = 4) out float v_side;

layout(set = 1, binding = 0) uniform Uniforms {
    mat4 view_proj;
    vec4 light_dir;
} u;

void main() {
    vec4 clip = u.view_proj * vec4(in_pos, 1.0);
    gl_Position = clip;
    v_uv = in_uv;
    v_palette = in_palette;
    float lambert = max(dot(normalize(in_normal), normalize(u.light_dir.xyz)), 0.0);
    v_light = in_shade * (0.55 + 0.45 * lambert);
    v_depth = clip.w;
    v_side = in_side;
}
