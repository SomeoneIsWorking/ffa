#version 450
// Billboard vertex stage. The quad's world position is its FOOT; the offset is applied in camera
// space so the sprite always faces the viewer while staying planted on the floor.
layout(location = 0) in vec3 in_pos;
layout(location = 1) in vec2 in_uv;
layout(location = 2) in vec2 in_offset;
layout(location = 3) in float in_palette;

layout(location = 0) out vec2 v_uv;
layout(location = 1) out float v_palette;

layout(set = 1, binding = 0) uniform Uniforms {
    mat4 view_proj;
    vec4 camera_right;   // xyz: camera right vector in world space
} u;

void main() {
    vec3 world = in_pos + u.camera_right.xyz * in_offset.x + vec3(0.0, in_offset.y, 0.0);
    gl_Position = u.view_proj * vec4(world, 1.0);
    v_uv = in_uv;
    v_palette = in_palette;
}
