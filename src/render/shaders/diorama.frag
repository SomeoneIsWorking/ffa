#version 450
// Fragment stage. The depth output feeds a tilt-shift/DOF pass later; for now it only drives a
// gentle distance fade so the far edge of the diorama recedes.
layout(location = 0) in vec3 v_colour;
layout(location = 1) in float v_depth;
layout(location = 0) out vec4 out_colour;

void main() {
    float fade = clamp(1.0 - (v_depth - 8.0) * 0.030, 0.55, 1.0);
    out_colour = vec4(v_colour * fade, 1.0);
}
