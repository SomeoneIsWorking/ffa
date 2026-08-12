#include "probe/room_harvest.h"

#include "core/gbc_colour.h"
#include "lucent/log.h"

namespace ffa::probe {

void observe_room(const gb::Machine& machine, const game::StateView& view,
                  RoomHarvest& harvest) {
    const auto snap = view.sample(machine);
    std::array<std::uint8_t, game::kRoomW * game::kRoomH> pals{};
    const auto vram = machine.vram();
    // THE SCROLL IS AN OFFSET, NOT A REASON TO GIVE UP — the same correction the diorama already
    // made (see build_scene). This used to require SCX and SCY to be exactly zero, which is true
    // only of rooms that happen to be written at the tilemap origin; every other room is at a fixed
    // TILE-ALIGNED offset and is perfectly samplable. Measured cost of the old test on a 4000-frame
    // dx.state run: 3 of 6 harvested rooms carried no palette column at all. What genuinely cannot
    // be sampled is a scroll that is not a multiple of 8, where a cell straddles two tilemap
    // entries. Reported as absent in that case rather than guessed.
    const std::uint8_t scx = machine.peek(0xFF43), scy = machine.peek(0xFF42);
    const bool usable = vram.size() >= 0x4000 && (scx % 8) == 0 && (scy % 8) == 0;
    if (usable) {
        const std::size_t base = (machine.peek(0xFF40) & 0x08) ? 0x1C00 : 0x1800;
        // The BG map is 32x32 tiles and WRAPS, so the offset is taken modulo 32.
        const int tx0 = scx / 8, ty0 = scy / 8;
        for (int cy = 0; cy < game::kRoomH; ++cy)
            for (int cx = 0; cx < game::kRoomW; ++cx) {
                const int tx = (tx0 + cx * 2) & 31, ty = (ty0 + cy * 2) & 31;
                pals[cy * game::kRoomW + cx] =
                    vram[0x2000 + base + static_cast<std::size_t>(ty) * 32 + tx] & 0x07;
            }
    }
    // The colours themselves, GBC-corrected the same way the renderer corrects them, so a value
    // written here is the value the diorama draws.
    std::vector<float> bgp;
    if (machine.model() == gb::Model::kCgb) {
        const auto bg = machine.bg_palettes();
        if (bg.size() >= 64) {
            bgp.assign(32 * 3, 0.0f);
            for (int i = 0; i < 32; ++i) {
                const unsigned v = bg[i * 2] | bg[i * 2 + 1] << 8;
                core::gbc_correct(v & 0x1F, (v >> 5) & 0x1F, (v >> 10) & 0x1F, &bgp[i * 3]);
            }
        }
    }
    harvest.observe(snap, pals, usable, bgp);
}

}  // namespace ffa::probe
