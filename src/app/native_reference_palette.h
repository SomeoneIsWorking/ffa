// Hand-authored colour presentation for the native voxel world.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

namespace ffa::app {

inline constexpr std::size_t kNativeReferencePaletteColourCount = 32;
inline constexpr std::size_t kNativeReferencePaletteRgbCount    = kNativeReferencePaletteColourCount * 3;

// This is the user-facing presentation toggle. The authorial mode is deliberately independent
// from the DX reference: it is a checked-in style, not a translation of an image or ROM table.
enum class NativeReferencePaletteMode : std::uint8_t { kDmg, kAuthorial };

struct NativeReferencePaletteStyle {
    // Eight four-colour banks, stored as RGB triples for direct renderer upload.
    std::array<float, kNativeReferencePaletteRgbCount> palette_rgb{};
    std::array<float, 3> clear_rgb{};
    std::array<float, 3> shadow_rgb{};
    std::array<float, 3> outline_rgb{};
    float ambient_strength = 0.0f;
};

// Returns the stable production style for the selected native presentation mode.
const NativeReferencePaletteStyle& native_reference_palette_style(NativeReferencePaletteMode mode);

} // namespace ffa::app
