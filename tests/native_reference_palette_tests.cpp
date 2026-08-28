#include "app/native_reference_palette.h"

#include <cmath>
#include <iostream>
#include <string_view>

#include "core/dmg_palette.h"

namespace {

int checks   = 0;
int failures = 0;

void check(bool condition, std::string_view message) {
    ++checks;
    if (condition) return;
    ++failures;
    std::cerr << "FAIL: " << message << '\n';
}

bool near(float left, float right) { return std::abs(left - right) < 1.0e-6f; }

} // namespace

int main() {
    using ffa::app::native_reference_palette_style;
    using ffa::app::NativeReferencePaletteMode;

    const auto& dmg       = native_reference_palette_style(NativeReferencePaletteMode::kDmg);
    const auto& authorial = native_reference_palette_style(NativeReferencePaletteMode::kAuthorial);
    check(&dmg != &authorial, "the explicit mode toggle selects separate stable styles");
    check(dmg.palette_rgb.size() == 32 * 3 && authorial.palette_rgb.size() == 32 * 3,
          "both modes expose the renderer's eight four-colour banks");

    const auto dmg_shades = ffa::core::dmg_palette_rgb(0xd0);
    check(near(dmg.palette_rgb[0], dmg_shades[0]) && near(dmg.palette_rgb[11], dmg_shades[11]) &&
              near(dmg.palette_rgb[12], dmg_shades[0]),
          "DMG mode repeats the established four-shade presentation without a DX dependency");

    check(near(authorial.palette_rgb[0], 217.0f / 255.0f) && near(authorial.palette_rgb[1], 228.0f / 255.0f) &&
              near(authorial.palette_rgb[2], 176.0f / 255.0f),
          "authorial mode uses the checked-in foliage highlight colour");
    check(!near(authorial.palette_rgb[0], dmg.palette_rgb[0]) && authorial.ambient_strength > dmg.ambient_strength,
          "authorial colour and lighting style remain visibly distinct from DMG mode");
    check(authorial.clear_rgb[2] > authorial.clear_rgb[0] && authorial.shadow_rgb[0] < authorial.clear_rgb[0],
          "authorial world style supplies a cool clear tone and darker shadow tone");

    std::cout << "native_reference_palette_tests: " << checks << " checks, " << failures << " failed\n";
    return failures == 0 ? 0 : 1;
}
