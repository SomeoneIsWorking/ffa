#version 450
// Hand-designed artwork is already in colour: there is no palette lookup here, which is the point
// of it existing. It is drawn for this camera rather than being a Game Boy tile stood on end.
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_shade;
layout(location = 2) in float v_depth;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D art_atlas;
layout(set = 3, binding = 0) uniform Look {
    vec4 look;      // y: fog amount
} u;

void main() {
    vec4 texel = texture(art_atlas, v_uv);
    // Alpha TEST, not alpha blend. Pixel art wants hard edges, and discarding lets the quad write
    // depth honestly, so two pieces of artwork overlapping sort correctly whatever order they were
    // submitted in. Blending would make the draw order visible.
    if (texel.a < 0.5) discard;

    vec3 base = texel.rgb * v_shade;
    // The same aerial perspective the terrain gets, so artwork recedes with the room instead of
    // sitting in front of it.
    float fog = clamp((v_depth - 13.0) * 0.030, 0.0, 0.40) * u.look.y;
    out_colour = vec4(mix(base, vec3(0.30, 0.33, 0.46), fog), 1.0);
}
