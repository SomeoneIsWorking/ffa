#version 450
// The HD-2D grade: tilt-shift depth of field, bloom, vignette.
//
// The blur is driven by screen Y, not by the depth buffer. With a fixed diorama camera the two are
// equivalent — the top of the frame is the far wall and the bottom is the near one — and a
// tilt-shift by screen position is what gives the miniature-diorama read in the first place.
// If the camera ever becomes free, this must move to real depth; a screen-Y blur on a camera that
// can look up would blur the wrong things.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 out_colour;

layout(set = 2, binding = 0) uniform sampler2D scene;
layout(set = 3, binding = 0) uniform Post {
    vec4 texel;      // xy: 1/resolution, z: focus centre in [0,1] screen Y, w: focus half-height
    vec4 grade;      // x: blur radius in px, y: bloom strength, z: bloom threshold, w: vignette
} u;

// A 12-tap disc plus the centre. Enough at this resolution, and cheap enough to run every frame.
const vec2 kDisc[12] = vec2[12](
    vec2( 1.000,  0.000), vec2( 0.500,  0.866), vec2(-0.500,  0.866), vec2(-1.000,  0.000),
    vec2(-0.500, -0.866), vec2( 0.500, -0.866), vec2( 0.520,  0.300), vec2( 0.000,  0.600),
    vec2(-0.520,  0.300), vec2(-0.520, -0.300), vec2( 0.000, -0.600), vec2( 0.520, -0.300));

vec3 disc(vec2 uv, float radius) {
    vec3 sum = texture(scene, uv).rgb;
    for (int i = 0; i < 12; ++i) sum += texture(scene, uv + kDisc[i] * radius * u.texel.xy).rgb;
    return sum / 13.0;
}

void main() {
    vec3 sharp = texture(scene, v_uv).rgb;

    // Tilt-shift: in focus in a band around the subject, falling off toward both edges.
    float defocus = clamp((abs(v_uv.y - u.texel.z) - u.texel.w) / max(u.texel.w, 0.001), 0.0, 1.0);
    defocus *= defocus;
    vec3 base = mix(sharp, disc(v_uv, u.grade.x), defocus);

    // Bloom: a wide disc of the bright parts only, added back. This is what makes the lit floor
    // glow against the dark walls instead of sitting flat inside them.
    vec3 wide = disc(v_uv, u.grade.x * 3.2);
    vec3 bright = max(wide - vec3(u.grade.z), vec3(0.0)) / max(1.0 - u.grade.z, 0.001);
    base += bright * u.grade.y;

    // Vignette.
    vec2 d = (v_uv - 0.5) * vec2(1.0, 0.85);
    base *= 1.0 - u.grade.w * dot(d, d) * 2.4;
    base = max(base, vec3(0.0));

    // A shoulder on the HIGHLIGHTS ONLY, so bloom cannot clip to flat white while the midtones
    // keep their contrast. The previous curve, base/(base+0.85)*1.85, was a global tonemap: it
    // lifted a 0.6 midtone to 0.77 and turned the whole room milky once the artwork had real
    // tonal range of its own to preserve.
    const float knee = 0.72;
    vec3 over = max(base - knee, vec3(0.0));
    base = min(base, vec3(knee)) + over / (over + 0.55) * 0.55;
    out_colour = vec4(base, 1.0);
}
