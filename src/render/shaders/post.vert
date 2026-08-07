#version 450
// Fullscreen triangle from the vertex index alone — no vertex buffer, no attributes.
layout(location = 0) out vec2 v_uv;

void main() {
    v_uv = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    // Y is inverted between the two: v = 0 is the texture's TOP row, while this renderer's clip
    // space puts +1 at the top of the screen. Mapping them straight across flipped the frame.
    gl_Position = vec4(v_uv.x * 2.0 - 1.0, 1.0 - v_uv.y * 2.0, 0.0, 1.0);
}
