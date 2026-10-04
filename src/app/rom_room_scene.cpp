#include "app/rom_room_scene.h"

#include <algorithm>
#include <array>

#include "core/gbc_colour.h"
#include "lucent/log.h"
#include "world/room_patterns.h"

namespace ffa::app {
namespace {

void make_dmg_palette(std::vector<float>& palette) {
    palette.assign(32 * 3, 0.0f);
    for (int pl = 0; pl < 8; ++pl) {
        for (int colour = 0; colour < 4; ++colour) {
            const float grey                                             = 1.0f - static_cast<float>(colour) * 0.30f;
            palette[static_cast<std::size_t>((pl * 4 + colour) * 3 + 0)] = grey * 0.94f;
            palette[static_cast<std::size_t>((pl * 4 + colour) * 3 + 1)] = grey;
            palette[static_cast<std::size_t>((pl * 4 + colour) * 3 + 2)] = grey * 0.86f;
        }
    }
}

bool decode_dx_palette(std::span<const std::uint8_t> image, int map, int rx, int ry,
                       std::array<std::uint8_t, 256>& tile_palette, std::vector<float>& palette) {
    if (image.size() < 0x13 * 0x4000) {
        make_dmg_palette(palette);
        return false;
    }

    const std::size_t scene = static_cast<std::size_t>(((rx & 0x0F) << 4) | (ry & 0x0F));
    const auto selector     = [&](int bias) {
        const std::size_t address = static_cast<std::size_t>(((map & 0x7F) + bias) << 8) | scene;
        return image[0x11 * 0x4000 + (address - 0x4000)];
    };

    const std::uint8_t attribute_selector = selector(0x41);
    const std::uint8_t raw_palette        = selector(0x61);
    // The two sentinel branches, decompiled from the DX patch. A $7f selector depends on live
    // [$d7d4], unavailable for a neighboring static room, so use the table's dominant entry and
    // say so in the log. A 0 selector is NOT block 0 and NOT block $1f: the scene load reaches
    // bank $10:$7f25 `ld a,$ea`, so the block is $ea. The `ld a,$1f` at bank $10:$405e is real but
    // is gated on [$c00c] != 0, and [$c00c] is entry 3's Y byte of wOAMBuffer ($c000-$c09f) — live
    // sprite state, so that rule was never ROM-derivable. Measured: block $ea is 32 of 32 BG
    // colours on three sentinel rooms, $1f is 4 of 32.
    const std::uint8_t palette_selector = raw_palette == 0 ? 0xEA : (raw_palette == 0x7F ? 0x5E : raw_palette);
    if (raw_palette == 0x7F) {
        lucent::debug("render",
                      "map ${:02x} room ({},{}): palette is computed from live [$d7d4]; using "
                      "the table's dominant ${:02x} for the static neighbor",
                      map, rx, ry, palette_selector);
    } else if (raw_palette == 0) {
        lucent::debug("render",
                      "map ${:02x} room ({},{}): palette table entry is 0, which the scene load "
                      "turns into block ${:02x} at bank $10:$7f25 — not block 0, not $1f",
                      map, rx, ry, palette_selector);
    }

    palette.assign(32 * 3, 0.0f);
    const std::size_t palette_address =
        0x10 * 0x4000 + (0x4100 + static_cast<std::size_t>(palette_selector) * 0x40 - 0x4000);
    for (int index = 0; index < 32; ++index) {
        const std::size_t at = palette_address + static_cast<std::size_t>(index) * 2;
        const unsigned value = image[at] | static_cast<unsigned>(image[at + 1]) << 8;
        core::gbc_correct(value & 0x1F, (value >> 5) & 0x1F, (value >> 10) & 0x1F,
                          &palette[static_cast<std::size_t>(index) * 3]);
    }

    const std::size_t page = 0x12 * 0x4000 + (static_cast<std::size_t>(attribute_selector + 0x41) * 0x100 - 0x4000);
    for (int tile = 0; tile < 256; ++tile) tile_palette[tile] = image[page + tile] & 0x07;
    return true;
}

} // namespace

RomRoomScene build_rom_room_scene(const world::RomData& rom, std::span<const std::uint8_t> dx_image, int map, int rx,
                                  int ry, const world::CliffEmbeddingLibrary& cliffs,
                                  const world::RoomSceneLibrary& rooms, const world::VoxLibrary& models,
                                  const render::Look& look, std::string& error,
                                  std::span<const float> palette_override) {
    RomRoomScene scene;
    const auto grid = rom.room_grid(map, rx, ry, error);
    if (grid.size() != static_cast<std::size_t>(world::kRoomW * world::kRoomH)) return scene;

    scene.room.map           = static_cast<std::uint8_t>(map);
    scene.room.x             = static_cast<std::uint8_t>(rx);
    scene.room.y             = static_cast<std::uint8_t>(ry);
    scene.room.encoding_type = rom.rooms(map).encoding;
    std::copy(grid.begin(), grid.end(), scene.room.tiles.begin());

    std::array<std::uint8_t, 256> tile_palette{};
    if (palette_override.empty()) {
        scene.dx_colour = decode_dx_palette(dx_image, map, rx, ry, tile_palette, scene.palette_rgb);
    } else {
        if (palette_override.size() != 32 * 3) {
            error = "native palette override must contain exactly 32 RGB colours";
            return {};
        }
        scene.palette_rgb.assign(palette_override.begin(), palette_override.end());
        scene.dx_colour = false;
    }

    scene.tile_atlas.assign(static_cast<std::size_t>(render::kBgAtlasW) * render::kBgAtlasH, 0u);
    for (int tile = 0; tile < 256; ++tile) {
        const auto pixels = rom.tile_pixels(map, tile);
        for (int row = 0; row < 8; ++row) {
            for (int col = 0; col < 8; ++col) {
                const std::size_t at = static_cast<std::size_t>((tile / 16) * 8 + row) * render::kBgAtlasW +
                                       static_cast<std::size_t>(tile % 16) * 8 + col;
                scene.tile_atlas[at] = pixels[static_cast<std::size_t>(row) * 8 + col];
            }
        }
    }

    const auto metatiles = rom.metatiles(map);
    scene.art.resize(static_cast<std::size_t>(world::kRoomW) * world::kRoomH);
    for (int cell = 0; cell < world::kRoomW * world::kRoomH; ++cell) {
        world::CellArt& art       = scene.art[static_cast<std::size_t>(cell)];
        const std::uint8_t source = scene.room.tiles[static_cast<std::size_t>(cell)];
        if (source >= metatiles.size()) continue;
        for (int quadrant = 0; quadrant < 4; ++quadrant) {
            const std::uint8_t tile   = metatiles[source].tiles[quadrant];
            art.sub[quadrant].tile    = tile;
            art.sub[quadrant].palette = tile_palette[tile];
            art.sub[quadrant].flip_x  = false;
            art.sub[quadrant].flip_y  = false;
        }
    }

    world::RoomScene composed =
        world::synthesize_room_scene(map, rx, ry, scene.room.tiles, cliffs.find(map), rooms.find(map, rx, ry));
    scene.mesh = std::make_shared<world::RoomMesh>(world::build_room_mesh(
        scene.room.tiles, metatiles, scene.art, nullptr, map, scene.tile_atlas, look.ambient_occlusion,
        models.empty() ? nullptr : &models, scene.palette_rgb, &composed, rooms.terrain(map, rx, ry)));
    return scene;
}

} // namespace ffa::app
