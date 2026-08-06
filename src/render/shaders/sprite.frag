#version 450
// The atlas stores colour INDICES, not colours, so every one of the eight OBJ palettes works from
// one upload — baking palette 0 into the atlas drew every character in the player's colours.
// Index 0 is transparent, as on the hardware. A negative palette marks a contact shadow.
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_palette;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D index_atlas;
layout(set = 3, binding = 0) uniform Palette {
    vec4 colour[32];     // 8 OBJ palettes x 4 entries, GBC-corrected
} p;

void main() {
    if (v_palette < 0.0) {
        float d = length(v_uv * 2.0 - 1.0);
        if (d > 1.0) discard;
        out_colour = vec4(0.02, 0.02, 0.05, 0.42 * (1.0 - d * d));
        return;
    }
    int idx = int(texture(index_atlas, v_uv).r * 255.0 + 0.5);
    if (idx == 0) discard;
    out_colour = vec4(p.colour[clamp(int(v_palette) * 4 + idx, 0, 31)].rgb, 1.0);
}
