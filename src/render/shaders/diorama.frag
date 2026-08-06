#version 450
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_palette;
layout(location = 2) in float v_light;
layout(location = 3) in float v_depth;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D index_atlas;
layout(set = 3, binding = 0) uniform Palettes {
    vec4 colour[32];      // 8 palettes x 4 colours, already GBC-corrected on the CPU
} p;

void main() {
    // The atlas stores a colour INDEX 0..3 in the red channel, scaled to 0..1.
    float idx = texture(index_atlas, v_uv).r;
    int slot = int(v_palette) * 4 + int(idx * 255.0 + 0.5);
    vec3 base = p.colour[clamp(slot, 0, 31)].rgb;

    // Aerial perspective: the far side of the diorama cools and lifts slightly, which is what sells
    // depth on a small scene far more than extra light does.
    float fog = clamp((v_depth - 14.0) * 0.035, 0.0, 0.45);
    vec3 lit = base * v_light;
    out_colour = vec4(mix(lit, vec3(0.34, 0.37, 0.50), fog), 1.0);
}
