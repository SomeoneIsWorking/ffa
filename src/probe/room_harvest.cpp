#include "probe/room_harvest.h"

#include "core/gbc_colour.h"
#include "lucent/log.h"

namespace ffa::probe {

void observe_room(const gb::Machine& machine, const game::StateView& view,
                  RoomHarvest& harvest) {
    const auto snap = view.sample(machine);
    std::array<std::uint8_t, game::kRoomW * game::kRoomH> pals{};
    const auto vram = machine.vram();
    // Only meaningful on a CGB (16 KiB of VRAM = two banks) and at scroll 0, where a room cell sits
    // at a known BG-map tile. Reported as absent otherwise rather than guessed.
    const bool usable =
        vram.size() >= 0x4000 && machine.peek(0xFF43) == 0 && machine.peek(0xFF42) == 0;
    if (usable) {
        const std::size_t base = (machine.peek(0xFF40) & 0x08) ? 0x1C00 : 0x1800;
        for (int cy = 0; cy < game::kRoomH; ++cy)
            for (int cx = 0; cx < game::kRoomW; ++cx)
                pals[cy * game::kRoomW + cx] =
                    vram[0x2000 + base + (cy * 2) * 32 + cx * 2] & 0x07;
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
