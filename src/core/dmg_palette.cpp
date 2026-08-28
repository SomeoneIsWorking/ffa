#include "core/dmg_palette.h"

namespace ffa::core {

std::array<float, 12> dmg_palette_rgb(std::uint8_t mapping) {
    std::array<float, 12> output{};
    for (int colour = 0; colour < 4; ++colour) {
        const int shade                                  = (mapping >> (colour * 2)) & 3;
        const float value                                = 1.0f - static_cast<float>(shade) * 0.30f;
        output[static_cast<std::size_t>(colour) * 3 + 0] = value * 0.94f;
        output[static_cast<std::size_t>(colour) * 3 + 1] = value;
        output[static_cast<std::size_t>(colour) * 3 + 2] = value * 0.86f;
    }
    return output;
}

} // namespace ffa::core
