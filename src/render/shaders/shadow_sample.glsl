// Shared three-by-three PCF lookup for terrain and hand-woven models.
float shadow_visibility(sampler2D shadow_depth, vec4 shadow_position, float bias) {
    vec3 coordinate = shadow_position.xyz / shadow_position.w;
    // Render-target row zero is the TOP, while clip +Y is also the top. Converting clip Y with the
    // usual OpenGL `* .5 + .5` mirrors the lookup and compares each receiver against unrelated
    // geometry, producing one enormous diagonal false shadow across the room.
    vec2 uv = vec2(coordinate.x * 0.5 + 0.5, 0.5 - coordinate.y * 0.5);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))) || coordinate.z < 0.0 ||
        coordinate.z > 1.0) {
        return 1.0;
    }

    float visibility = 0.0;
    vec2 texel = 1.0 / vec2(textureSize(shadow_depth, 0));
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            float stored = texture(shadow_depth, uv + vec2(x, y) * texel).r;
            visibility += coordinate.z - bias <= stored ? 1.0 : 0.0;
        }
    }
    return visibility / 9.0;
}
