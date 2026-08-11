// The Game Boy Color's screen was not linear, so raw BGR555 out of palette RAM looks muddy and
// dark on a modern display. This is the standard correction — the same shape SameBoy uses for its
// "modern" modes — and without it the diorama comes out grey-green sludge.
//
// It lives here rather than in whichever file needed it first because THREE places now convert
// guest palettes to RGB: the scene builder, the OBJ palette dump, and the room harvest that feeds
// the coverage database. If they ever disagreed, a harvested colour would not match the colour the
// renderer drew from the same bytes, and the mismatch would look like a palette bug.
#pragma once

#include <algorithm>

namespace ffa::core {

inline void gbc_correct(int r5, int g5, int b5, float out[3]) {
    const float r = r5 / 31.0f, g = g5 / 31.0f, b = b5 / 31.0f;
    out[0] = (r * 26.0f + g * 4.0f + b * 2.0f) / 32.0f;
    out[1] = (g * 24.0f + b * 8.0f) / 32.0f;
    out[2] = (r * 6.0f + g * 4.0f + b * 22.0f) / 32.0f;
    for (int i = 0; i < 3; ++i) out[i] = std::clamp(out[i], 0.0f, 1.0f);
}

}  // namespace ffa::core
