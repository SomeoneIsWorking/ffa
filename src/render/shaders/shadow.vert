#version 450
// Depth-only directional shadow caster. Both terrain and model streams put position at location 0;
// separate pipelines supply their different vertex strides to this one shader.
layout(location = 0) in vec3 in_pos;

layout(set = 1, binding = 0) uniform ShadowUniforms {
    mat4 light_view_proj;
} u;

void main() {
    gl_Position = u.light_view_proj * vec4(in_pos, 1.0);
}
