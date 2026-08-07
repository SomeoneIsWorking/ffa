#version 450
// Hand-designed artwork stands as a plain world-space quad. Unlike the character billboards it is
// not turned toward the camera in the shader: the diorama camera sits on the +z axis with no yaw,
// so a quad authored facing +z already faces it, and a picture that is meant to be a wall must not
// swing when the camera pitch changes.
layout(location = 0) in vec3 in_pos;
layout(location = 1) in vec2 in_uv;
layout(location = 2) in float in_shade;

layout(location = 0) out vec2 v_uv;
layout(location = 1) out float v_shade;
layout(location = 2) out float v_depth;

// Same block the terrain pass pushes, member for member: the whole struct is uploaded, so a
// shorter declaration here would silently read light_dir as look.
layout(set = 1, binding = 0) uniform Uniforms {
    mat4 view_proj;
    vec4 light_dir;
    vec4 look;      // x: directional amount, y: fog amount
} u;

void main() {
    vec4 clip = u.view_proj * vec4(in_pos, 1.0);
    gl_Position = clip;
    v_uv = in_uv;
    v_shade = in_shade;
    v_depth = clip.w;
}
