#include "app/live_palette.h"

#include <cstdint>

#include "core/gbc_colour.h"
#include "gb/machine.h"

namespace ffa::app {
namespace {

void fill_dmg_palette(std::vector<float>& out, std::uint8_t mapping) {
    for (int palette = 0; palette < 8; ++palette) {
        for (int colour = 0; colour < 4; ++colour) {
            const int shade                     = (mapping >> (colour * 2)) & 3;
            const float value                   = 1.0f - shade * 0.30f;
            out[(palette * 4 + colour) * 3 + 0] = value * 0.94f;
            out[(palette * 4 + colour) * 3 + 1] = value;
            out[(palette * 4 + colour) * 3 + 2] = value * 0.86f;
        }
    }
}

void fill_cgb_palette(std::vector<float>& out, std::span<const std::uint8_t> bytes) {
    for (int colour = 0; colour < 32; ++colour) {
        const unsigned value = bytes[colour * 2] | bytes[colour * 2 + 1] << 8;
        core::gbc_correct(value & 0x1F, (value >> 5) & 0x1F, (value >> 10) & 0x1F, &out[colour * 3]);
    }
}

} // namespace

LivePalette build_live_palette(const gb::Machine& machine, bool dx_colours) {
    LivePalette result;
    result.cgb_hardware = machine.model() == gb::Model::kCgb && machine.vram().size() >= 0x4000;
    result.background.assign(32 * 3, 0.0f);
    result.objects.assign(32 * 3, 0.0f);

    const auto background = machine.bg_palettes();
    const auto objects    = machine.obj_palettes();
    if (result.cgb_hardware && dx_colours && background.size() >= 64 && objects.size() >= 64) {
        fill_cgb_palette(result.background, background);
        fill_cgb_palette(result.objects, objects);
    } else {
        fill_dmg_palette(result.background, machine.peek(0xFF47));
        // OBJ palette selection remains per sprite. Repeat OBP0/OBP1 over the eight shader slots.
        for (int palette = 0; palette < 8; ++palette) {
            std::vector<float> four(32 * 3, 0.0f);
            fill_dmg_palette(four, machine.peek(palette & 1 ? 0xFF49 : 0xFF48));
            for (int colour = 0; colour < 4; ++colour) {
                for (int channel = 0; channel < 3; ++channel) {
                    result.objects[(palette * 4 + colour) * 3 + channel] = four[colour * 3 + channel];
                }
            }
        }
    }
    return result;
}

} // namespace ffa::app
