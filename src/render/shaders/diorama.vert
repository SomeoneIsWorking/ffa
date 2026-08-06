#version 450
// Diorama vertex stage: model-view-projection, plus a simple directional term so the extruded
// geometry reads as 3D before any real lighting exists.
layout(location = 0) in vec3 in_pos;
layout(location = 1) in vec3 in_normal;
layout(location = 2) in vec3 in_colour;

layout(location = 0) out vec3 v_colour;
layout(location = 1) out float v_depth;

layout(set = 1, binding = 0) uniform Uniforms {
    mat4 view_proj;
    vec4 light_dir;   // xyz normalised, w unused
} u;

void main() {
    vec4 clip = u.view_proj * vec4(in_pos, 1.0);
    gl_Position = clip;
    float lambert = max(dot(normalize(in_normal), normalize(u.light_dir.xyz)), 0.0);
    v_colour = in_colour * (0.45 + 0.55 * lambert);
    v_depth = clip.w;
}
