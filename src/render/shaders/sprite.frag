#version 450
// The atlas stores colour INDICES, not colours, so every one of the eight OBJ palettes works from
// one upload — baking palette 0 into the atlas drew every character in the player's colours.
// Index 0 is transparent, as on the hardware. A negative palette marks a contact shadow.
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_palette;
layout(location = 2) in float v_guest_y;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D index_atlas;
layout(set = 3, binding = 0) uniform Palette {
    vec4 static_colour[32];  // frame-wide palettes; always authoritative for palettes 6-7
    vec4 leading_colour[24]; // palettes 0-5 as scanline 0 begins
    vec4 transition_colour[384]; // 16 complete six-palette transition payloads
    vec4 transition_range[16];   // x first scanline, y last scanline
    vec4 raster;                 // x active, y ordered transition count
} p;

vec3 palette_colour(int palette, int index) {
    if (p.raster.x < 0.5 || palette >= 6) {
        return p.static_colour[clamp(palette * 4 + index, 0, 31)].rgb;
    }

    int transition_count = clamp(int(p.raster.y + 0.5), 0, 16);
    int latest_transition = -1;
    for (int transition = 0; transition < 16; ++transition) {
        if (transition < transition_count && v_guest_y >= p.transition_range[transition].x) {
            latest_transition = transition;
        }
    }
    if (latest_transition >= 0) {
        int transition_colour = latest_transition * 24 + palette * 4 + index;
        return p.transition_colour[transition_colour].rgb;
    }
    return p.leading_colour[clamp(palette * 4 + index, 0, 23)].rgb;
}

void main() {
    if (v_palette < 0.0) {
        float d = length(v_uv * 2.0 - 1.0);
        if (d > 1.0) discard;
        out_colour = vec4(0.02, 0.02, 0.05, 0.42 * (1.0 - d * d));
        return;
    }
    int idx = int(texture(index_atlas, v_uv).r * 255.0 + 0.5);
    if (idx == 0) discard;
    out_colour = vec4(palette_colour(int(v_palette), idx), 1.0);
}
