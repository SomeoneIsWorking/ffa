#version 450
// Terrain vertex stage. Colour is NOT baked in: a top face samples a colour-index atlas of the
// game's own tile artwork and looks the real colour up in the palette table, so what lands on the
// geometry is the game's art rather than an average of it.
layout(location = 0) in vec3 in_pos;
layout(location = 1) in vec3 in_normal;
layout(location = 2) in vec2 in_uv;
layout(location = 3) in float in_palette;
layout(location = 4) in float in_shade;
layout(location = 5) in float in_billboard_offset;
layout(location = 6) in float in_billboard_enabled;

layout(location = 0) out vec2 v_uv;
layout(location = 1) out float v_palette;
layout(location = 2) out vec3 v_normal;
layout(location = 3) out float v_shade;
layout(location = 4) out float v_depth;
layout(location = 5) out float v_fog;
layout(location = 6) out vec4 v_shadow_pos;
layout(location = 7) out float v_shadow_strength;
layout(location = 8) out float v_light_strength;
layout(location = 9) out vec3 v_light_dir;

layout(set = 1, binding = 0) uniform Uniforms {
    mat4 view_proj;
    vec4 light_dir;
    vec4 look;          // x: directional, y: fog, z: cast-shadow strength
    vec4 camera_right;  // horizontal right, for `face=camera` upright pictures
    mat4 shadow_view_proj;
} u;

void main() {
    vec3 world = in_pos;
    vec3 normal = in_normal;
    if (in_billboard_enabled > 0.5) {
        world += u.camera_right.xyz * in_billboard_offset;
        // right x up points from the plane toward the camera at every yaw.
        normal = normalize(cross(u.camera_right.xyz, vec3(0.0, 1.0, 0.0)));
    }
    vec4 clip = u.view_proj * vec4(world, 1.0);
    gl_Position = clip;
    v_uv = in_uv;
    v_palette = in_palette;
    v_normal = normal;
    v_shade = in_shade;
    v_depth = clip.w;
    v_fog = u.look.y;
    v_shadow_pos = u.shadow_view_proj * vec4(world, 1.0);
    v_shadow_strength = u.look.z;
    v_light_strength = u.look.x;
    v_light_dir = normalize(u.light_dir.xyz);
}
