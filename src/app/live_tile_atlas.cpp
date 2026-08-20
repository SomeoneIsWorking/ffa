#include "app/live_tile_atlas.h"

#include <cstddef>

#include "gb/machine.h"
#include "render/diorama.h"

namespace ffa::app {
namespace {

void decode_tile(std::vector<std::uint8_t>& atlas, std::span<const std::uint8_t> vram, std::size_t address,
                 std::size_t slot) {
    for (int row = 0; row < 8; ++row) {
        const std::size_t offset = address + row * 2;
        if (offset + 1 >= vram.size()) break;
        const std::uint8_t low  = vram[offset];
        const std::uint8_t high = vram[offset + 1];
        for (int column = 0; column < 8; ++column) {
            const int bit   = 7 - column;
            const int index = ((low >> bit) & 1) | (((high >> bit) & 1) << 1);
            atlas[((slot / 16) * 8 + row) * render::kBgAtlasW + (slot % 16) * 8 + column] =
                static_cast<std::uint8_t>(index);
        }
    }
}

} // namespace

LiveTileAtlases build_live_tile_atlases(const gb::Machine& machine) {
    LiveTileAtlases result;
    const auto vram          = machine.vram();
    const std::size_t pixels = static_cast<std::size_t>(render::kBgAtlasW) * render::kBgAtlasH;
    result.background.assign(pixels, 0);
    result.objects.assign(pixels, 0);

    const bool unsigned_background = (machine.peek(0xFF40) & 0x10) != 0;
    const int banks                = vram.size() >= 0x4000 ? 2 : 1;
    for (int bank = 0; bank < banks; ++bank) {
        for (int tile = 0; tile < 256; ++tile) {
            const std::size_t bank_address = static_cast<std::size_t>(bank) * 0x2000;
            const std::size_t slot         = static_cast<std::size_t>(bank) * 256 + tile;
            const std::size_t background_address =
                bank_address + (unsigned_background
                                    ? static_cast<std::size_t>(tile) * 16
                                    : static_cast<std::size_t>(0x1000 + static_cast<std::int8_t>(tile) * 16));
            decode_tile(result.background, vram, background_address, slot);
            decode_tile(result.objects, vram, bank_address + static_cast<std::size_t>(tile) * 16, slot);
        }
    }
    return result;
}

} // namespace ffa::app
