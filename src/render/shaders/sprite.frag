#version 450
// Colour 0 is transparent for Game Boy sprites; the atlas encodes that as alpha 0.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 out_colour;
layout(set = 2, binding = 0) uniform sampler2D atlas;

void main() {
    vec4 c = texture(atlas, v_uv);
    if (c.a < 0.5) discard;
    out_colour = c;
}
