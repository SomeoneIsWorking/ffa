// Reconstructs the active room's background presentation from semantic game state and ROM data.
//
// The room grid comes from live wRoomTiles, so door/script overlays survive. Artwork comes from the
// already-verified executed image, and colour selectors come from named WRAM mirrors plus that same
// image. RomData supplies the supported base revision's decoded map-header and collision structure.
// No tilemap, VRAM, palette RAM, or PPU register is an input to this boundary.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <vector>

#include "game/state.h"
#include "world/diorama_mesh.h"
#include "world/rom_data.h"

namespace ffa::app {

struct NativeBackground {
    std::vector<std::uint8_t> tile_atlas;
    std::vector<float> palette_rgb;
    std::vector<world::CellArt> art;
    bool dx_colours                          = false;
    std::uint8_t attribute_selector          = 0;
    std::uint8_t background_palette_selector = 0;
};

// Tiles $00-$07 are a logical animation window. The game maps each logical source tile to a
// physical bank-0 graphics slot and updates that slot through the same VBlank copy queue used by
// object artwork. The queue observer supplies the last proved-presented bytes here; an invalid
// entry means that exact history is unavailable (not that a guessed ROM frame should be used).
struct NativeBackgroundAnimatedTile {
    std::array<std::uint8_t, 16> raw{};
    bool valid = false;
};

// Native BG art has one semantic 256-tile set. The GPU contract retains space for two 256-tile
// banks, but only the upper 128x128 half is populated; the lower half is explicitly zero/invalid,
// never a duplicated source. Ordinary room attributes resolve to palette indices and cannot select
// that second bank.
inline constexpr int kNativeBgAtlasW = world::kBgAtlasCols * 8;
inline constexpr int kNativeBgAtlasH = world::kBgAtlasRows * 8;

// Builds into a temporary and publishes `out` only on success, so a rejected selector or room
// cannot leave a plausible partial scene behind. `executed_image` must be the base or DX image
// already SHA-1-verified by RomSource; this seam bounds-checks every header-derived range instead of
// duplicating that provisioning hash on every rendered scene. `wram` is SameBoy's direct RAM layout:
// $c000 is offset 0 and WRAM bank 1's $d000 window starts at offset $1000.
bool build_native_background(const world::RomData& rom, const game::Room& room,
                             std::span<const std::uint8_t> executed_image, std::span<const std::uint8_t> wram,
                             std::span<const NativeBackgroundAnimatedTile, 8> two_frame_tiles, bool dx_colours,
                             NativeBackground& out, std::string& error);

} // namespace ffa::app
