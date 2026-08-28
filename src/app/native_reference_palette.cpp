#include "app/native_reference_palette.h"

#include <algorithm>

#include "core/dmg_palette.h"

namespace ffa::app {
namespace {

constexpr float channel(std::uint32_t colour, int shift) {
    return static_cast<float>((colour >> shift) & 0xffU) / 255.0f;
}

constexpr std::array<float, 3> rgb(std::uint32_t colour) {
    return {channel(colour, 16), channel(colour, 8), channel(colour, 0)};
}

constexpr std::array<std::uint32_t, kNativeReferencePaletteColourCount> kAuthorialColours = {
    // Foliage
    0xd9e4b0,
    0x9aba70,
    0x4f7b4d,
    0x203f37,
    // Earth
    0xf1d5a0,
    0xc28a5a,
    0x784d3e,
    0x3b2c35,
    // Water
    0xb8d8d8,
    0x69a9ae,
    0x3e6b86,
    0x26364f,
    // Stone
    0xe3d9bf,
    0xa59e8d,
    0x646575,
    0x34384e,
    // Ember
    0xf2c0a4,
    0xd57968,
    0x974d58,
    0x4a3044,
    // Gold
    0xf6e8a5,
    0xd9b95b,
    0x9d713d,
    0x4f3b38,
    // Violet
    0xe3d3ea,
    0xb39bcb,
    0x725d8e,
    0x3e355e,
    // Moonlight
    0xd9e5e5,
    0x92a9b5,
    0x536b85,
    0x293750,
};

constexpr std::array<float, kNativeReferencePaletteRgbCount> authorial_palette_rgb() {
    std::array<float, kNativeReferencePaletteRgbCount> result{};
    for (std::size_t index = 0; index < kAuthorialColours.size(); ++index) {
        const auto colour     = rgb(kAuthorialColours[index]);
        result[index * 3 + 0] = colour[0];
        result[index * 3 + 1] = colour[1];
        result[index * 3 + 2] = colour[2];
    }
    return result;
}

NativeReferencePaletteStyle make_dmg_style() {
    NativeReferencePaletteStyle result;
    const std::array<float, 12> shades = core::dmg_palette_rgb(0xd0);
    for (std::size_t bank = 0; bank < 8; ++bank) {
        std::copy(shades.begin(), shades.end(), result.palette_rgb.begin() + bank * shades.size());
    }
    result.clear_rgb        = {0.14f, 0.15f, 0.17f};
    result.shadow_rgb       = {0.08f, 0.09f, 0.11f};
    result.outline_rgb      = {0.12f, 0.13f, 0.15f};
    result.ambient_strength = 0.78f;
    return result;
}

constexpr NativeReferencePaletteStyle make_authorial_style() {
    NativeReferencePaletteStyle result;
    result.palette_rgb      = authorial_palette_rgb();
    result.clear_rgb        = rgb(0x182338);
    result.shadow_rgb       = rgb(0x111827);
    result.outline_rgb      = rgb(0x20243a);
    result.ambient_strength = 0.86f;
    return result;
}

} // namespace

const NativeReferencePaletteStyle& native_reference_palette_style(NativeReferencePaletteMode mode) {
    static const NativeReferencePaletteStyle dmg          = make_dmg_style();
    static constexpr NativeReferencePaletteStyle authored = make_authorial_style();
    return mode == NativeReferencePaletteMode::kAuthorial ? authored : dmg;
}

} // namespace ffa::app
