#version 450
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_palette;
layout(location = 2) in float v_light;
layout(location = 3) in float v_depth;
layout(location = 4) in float v_side;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D index_atlas;
layout(set = 3, binding = 0) uniform Palettes {
    vec4 colour[32];      // 8 palettes x 4 colours, already GBC-corrected on the CPU
} p;

void main() {
    int pal = int(v_palette) * 4;
    vec3 base;
    if (v_side < 0.0) {
        // Top face: the game's own artwork. The atlas stores a colour INDEX 0..3 in red.
        float idx = texture(index_atlas, v_uv).r;
        base = p.colour[clamp(pal + int(idx * 255.0 + 0.5), 0, 31)].rgb;
    } else {
        // Side face: a Game Boy metatile is drawn from above and has no vertical face to sample,
        // so this is a gradient between the cell palette's two darkest colours — the material's
        // own hue, deepening toward the base. Painting the top-down art here instead produced
        // meaningless streaks.
        vec3 dark = p.colour[clamp(pal + 3, 0, 31)].rgb;
        vec3 mid = p.colour[clamp(pal + 2, 0, 31)].rgb;
        base = mix(dark * 0.75, mix(dark, mid, 0.65), smoothstep(0.0, 1.0, v_side));
    }

    // Aerial perspective: the far side of the diorama cools and lifts slightly, which is what sells
    // depth on a small scene far more than extra light does.
    float fog = clamp((v_depth - 13.0) * 0.030, 0.0, 0.40);
    vec3 lit = base * v_light;
    out_colour = vec4(mix(lit, vec3(0.30, 0.33, 0.46), fog), 1.0);
}
