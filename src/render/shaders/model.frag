#version 450
layout(location = 0) in vec3 v_colour;
layout(location = 1) in float v_light;
layout(location = 2) in float v_depth;
layout(location = 3) in float v_fog;
layout(location = 0) out vec4 out_colour;

void main() {
    // The same aerial perspective the terrain gets, so a woven model sits in the same room as the
    // game's own pixels rather than floating in front of them.
    float fog = clamp((v_depth - 13.0) * 0.030, 0.0, 0.40) * v_fog;
    out_colour = vec4(mix(v_colour * v_light, vec3(0.30, 0.33, 0.46), fog), 1.0);
}
