// Shared 16-tap Poisson Disc PCF shadow lookup for terrain and hand-woven models.
float shadow_visibility(sampler2D shadow_depth, vec4 shadow_position, float bias) {
    vec3 coordinate = shadow_position.xyz / shadow_position.w;
    // Render-target row zero is the TOP, while clip +Y is also the top.
    vec2 uv = vec2(coordinate.x * 0.5 + 0.5, 0.5 - coordinate.y * 0.5);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))) || coordinate.z < 0.0 ||
        coordinate.z > 1.0) {
        return 1.0;
    }

    const vec2 kPoisson16[16] = vec2[16](
        vec2(-0.94201624, -0.39906216),
        vec2( 0.94558609, -0.76890725),
        vec2(-0.09418410, -0.92938870),
        vec2( 0.34495938,  0.29387760),
        vec2(-0.91588581,  0.45771432),
        vec2(-0.81544232, -0.87912464),
        vec2(-0.38277543,  0.27676845),
        vec2( 0.97484398,  0.75648377),
        vec2( 0.44323325, -0.97511554),
        vec2( 0.53742981, -0.47373420),
        vec2(-0.26496911, -0.41893023),
        vec2( 0.79197514,  0.19090188),
        vec2(-0.24188840,  0.99706507),
        vec2(-0.81409955,  0.91437590),
        vec2( 0.19984126,  0.78641367),
        vec2( 0.14383161, -0.14100790)
    );

    float visibility = 0.0;
    vec2 texel = 1.0 / vec2(textureSize(shadow_depth, 0));
    float current_depth = coordinate.z - bias;
    for (int i = 0; i < 16; ++i) {
        float stored = texture(shadow_depth, uv + kPoisson16[i] * texel * 1.5).r;
        visibility += (current_depth <= stored) ? 1.0 : 0.0;
    }
    return visibility / 16.0;
}
