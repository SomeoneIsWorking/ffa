#include "app/native_background.h"

#include <array>
#include <cstddef>
#include <format>
#include <utility>

#include "core/gbc_colour.h"

namespace ffa::app {
namespace {

constexpr std::size_t kRomBankSize               = 0x4000;
constexpr std::size_t kBaseImageSize             = 256 * 1024;
constexpr std::size_t kDxImageSize               = 1024 * 1024;
constexpr int kDxBackgroundPaletteBank           = 0x10;
constexpr int kDxBackgroundAttributeBank         = 0x12;
constexpr int kMetatileTableBank                 = 0x08;
constexpr std::uint16_t kDxBackgroundPaletteBase = 0x4100;
constexpr int kDxAttributePageBias               = 0x41;
constexpr std::size_t kDxAttributeSelectorOffset = 0x1C00; // WRAM bank 1, $dc00
constexpr std::size_t kDxPaletteSelectorOffset   = 0x1C02; // WRAM bank 1, $dc02
constexpr std::size_t kDmgBgPaletteOffset        = 0x00AA; // wVideoBGP, $c0aa
constexpr std::size_t kBackgroundDrawXOffset     = 0x0342; // wBackgroundDrawPositionX, $c342
constexpr std::size_t kBackgroundDrawYOffset     = 0x0343; // wBackgroundDrawPositionY, $c343
constexpr std::size_t kDxBank19GuardMapOffset    = 0x040E; // $c40e
constexpr std::size_t kDxBank19GuardRoomOffset   = 0x040F; // $c40f
constexpr std::size_t kAnimatedTileBufferOffset  = 0x12F0; // WRAM bank 1, $d2f0
constexpr int kAnimatedTileFirst                 = 0x08;
constexpr int kAnimatedTileLast                  = 0x10;
constexpr std::uint16_t kBackgroundMapAddress    = 0x9800;

bool image_bytes(std::span<const std::uint8_t> image, int bank, std::uint16_t address, std::size_t count,
                 std::span<const std::uint8_t>& bytes) {
    if (address < 0x4000 || address >= 0x8000 || count > 0x8000 - address) return false;
    const std::size_t offset = static_cast<std::size_t>(bank) * kRomBankSize + (address - 0x4000);
    if (offset > image.size() || count > image.size() - offset) return false;
    bytes = image.subspan(offset, count);
    return true;
}

void fill_dmg_palette(std::vector<float>& palette, std::uint8_t mapping) {
    palette.assign(32 * 3, 0.0f);
    for (int slot = 0; slot < 8; ++slot) {
        for (int colour = 0; colour < 4; ++colour) {
            const int shade      = (mapping >> (colour * 2)) & 3;
            const float value    = 1.0f - static_cast<float>(shade) * 0.30f;
            const std::size_t at = static_cast<std::size_t>((slot * 4 + colour) * 3);
            palette[at + 0]      = value * 0.94f;
            palette[at + 1]      = value;
            palette[at + 2]      = value * 0.86f;
        }
    }
}

bool fill_dx_palette(std::span<const std::uint8_t> image, std::uint8_t selector, std::vector<float>& palette,
                     std::string& error) {
    const unsigned address = kDxBackgroundPaletteBase + static_cast<unsigned>(selector) * 0x40;
    if (address >= 0x8000) {
        error = std::format("live DX background palette selector ${:02x} addresses ${:04x}, outside bank $10", selector,
                            address);
        return false;
    }

    std::span<const std::uint8_t> bytes;
    if (!image_bytes(image, kDxBackgroundPaletteBank, static_cast<std::uint16_t>(address), 64, bytes)) {
        error = std::format("executed image has {} bytes, too few for DX background palette ${:02x} "
                            "at bank $10:${:04x}",
                            image.size(), selector, address);
        return false;
    }

    palette.assign(32 * 3, 0.0f);
    for (int colour = 0; colour < 32; ++colour) {
        const std::size_t at = static_cast<std::size_t>(colour) * 2;
        const unsigned value = bytes[at] | static_cast<unsigned>(bytes[at + 1]) << 8;
        core::gbc_correct(value & 0x1F, (value >> 5) & 0x1F, (value >> 10) & 0x1F,
                          &palette[static_cast<std::size_t>(colour) * 3]);
    }
    return true;
}

std::array<std::uint8_t, 64> decode_tile(std::span<const std::uint8_t> bytes) {
    std::array<std::uint8_t, 64> pixels{};
    for (int row = 0; row < 8; ++row) {
        const std::uint8_t low  = bytes[static_cast<std::size_t>(row) * 2];
        const std::uint8_t high = bytes[static_cast<std::size_t>(row) * 2 + 1];
        for (int column = 0; column < 8; ++column) {
            const int bit = 7 - column;
            pixels[static_cast<std::size_t>(row) * 8 + static_cast<std::size_t>(column)] =
                static_cast<std::uint8_t>(((low >> bit) & 1) | (((high >> bit) & 1) << 1));
        }
    }
    return pixels;
}

void write_atlas_tile(std::vector<std::uint8_t>& atlas, std::size_t slot, const std::array<std::uint8_t, 64>& pixels) {
    for (int row = 0; row < 8; ++row) {
        for (int column = 0; column < 8; ++column) {
            const std::size_t destination = (slot / 16 * 8 + static_cast<std::size_t>(row)) * kNativeBgAtlasW +
                                            slot % 16 * 8 + static_cast<std::size_t>(column);
            atlas[destination] = pixels[static_cast<std::size_t>(row) * 8 + static_cast<std::size_t>(column)];
        }
    }
}

bool build_tile_atlas(const world::RomData& rom, const game::Room& room, std::span<const std::uint8_t> executed_image,
                      std::span<const std::uint8_t> wram,
                      std::span<const NativeBackgroundAnimatedTile, 8> two_frame_tiles, bool dx_image,
                      std::vector<std::uint8_t>& atlas, std::string& error) {
    const auto& header = rom.header(room.map);
    int graphics_bank  = header.gfx_bank;
    if (dx_image && room.map == 0x07 && room.x == 0) {
        if (wram.size() <= kDxBank19GuardRoomOffset) {
            error =
                std::format("direct WRAM has {} bytes, too few for DX graphics-bank guard $c40e/$c40f", wram.size());
            return false;
        }
        if (wram[kDxBank19GuardMapOffset] != 0x0F || wram[kDxBank19GuardRoomOffset] != 0x05) graphics_bank = 0x19;
    }

    std::span<const std::uint8_t> graphics;
    if (!image_bytes(executed_image, graphics_bank, header.gfx_addr, 256 * 16, graphics)) {
        error = std::format("executed image has {} bytes, too few for map ${:02x}'s graphics at "
                            "bank ${:02x}:${:04x}",
                            executed_image.size(), room.map, graphics_bank, header.gfx_addr);
        return false;
    }

    atlas.assign(static_cast<std::size_t>(kNativeBgAtlasW) * kNativeBgAtlasH, 0u);
    for (int tile = 0; tile < 256; ++tile) {
        const auto pixels = decode_tile(graphics.subspan(static_cast<std::size_t>(tile) * 16, 16));
        write_atlas_tile(atlas, static_cast<std::size_t>(tile), pixels);
    }
    for (std::size_t tile = 0; tile < two_frame_tiles.size(); ++tile) {
        if (!two_frame_tiles[tile].valid) continue;
        write_atlas_tile(atlas, tile, decode_tile(two_frame_tiles[tile].raw));
    }
    const std::size_t animated_bytes = static_cast<std::size_t>(kAnimatedTileLast - kAnimatedTileFirst + 1) * 16;
    if (wram.size() < kAnimatedTileBufferOffset + animated_bytes) {
        error = std::format("direct WRAM has {} bytes, too few for animated BG tile buffers $d2f0-$d37f", wram.size());
        return false;
    }
    for (int tile = kAnimatedTileFirst; tile <= kAnimatedTileLast; ++tile) {
        const std::size_t offset = kAnimatedTileBufferOffset + static_cast<std::size_t>(tile - kAnimatedTileFirst) * 16;
        write_atlas_tile(atlas, static_cast<std::size_t>(tile), decode_tile(wram.subspan(offset, 16)));
    }
    return true;
}

bool executed_metatiles(const world::RomData& rom, int map, std::span<const std::uint8_t> executed_image,
                        std::span<const std::uint8_t>& table, std::string& error) {
    const auto& header      = rom.header(map);
    const std::size_t bytes = static_cast<std::size_t>(header.metatile_count) * world::kMetatileSize;
    if (!image_bytes(executed_image, kMetatileTableBank, header.metatile_addr, bytes, table)) {
        error = std::format("executed image has {} bytes, too few for map ${:02x}'s {}-byte metatile table at "
                            "bank $08:${:04x}",
                            executed_image.size(), map, bytes, header.metatile_addr);
        return false;
    }
    return true;
}

std::uint16_t background_address(std::uint8_t draw_x, std::uint8_t draw_y, int cell, int quadrant) {
    const int cell_x      = cell % world::kRoomW;
    const int cell_y      = cell / world::kRoomW;
    const unsigned tile_x = (static_cast<unsigned>(draw_x) + static_cast<unsigned>(cell_x * 2 + quadrant % 2)) & 0x1F;
    const unsigned tile_y = (static_cast<unsigned>(draw_y) + static_cast<unsigned>(cell_y * 2 + quadrant / 2)) & 0x1F;
    return static_cast<std::uint16_t>(kBackgroundMapAddress + tile_y * 32 + tile_x);
}

std::uint8_t resolve_dx_attribute(std::uint8_t page, std::uint8_t scene, std::uint8_t source_tile,
                                  std::uint16_t destination) {
    const std::uint8_t high = static_cast<std::uint8_t>(destination >> 8);
    const std::uint8_t low  = static_cast<std::uint8_t>(destination & 0xFF);

    if (page == 0x5A) return high == 0x98 && low < 0x80 ? 4 : 2;
    if (page == 0x5C) return (high & 1) != 0 || low >= 0x80 ? 3 : 6;
    if (page == 0x5B) {
        const bool pattern_a = ((scene & 1) != 0) != ((high & 1) != 0);
        if (pattern_a) {
            const std::uint8_t x = low & 0x1F;
            return x >= 2 && x < 14 ? 4 : 1;
        }

        if (scene == 0x75 && (low == 0xE6 || low == 0xE7)) return 1;
        if (low == 0xE6) return 4;
        const std::uint8_t x = low & 0x1F;
        return x >= 7 && x < 0x12 ? 4 : 1;
    }

    // The generic bank $12:$7f00 handler covers title/menu destinations and any future raw
    // sentinel outside the three room-specific pages above.
    if (source_tile == 0x31) return high == 0x99 || low == 0xED ? 3 : 2;
    if (high == 0x99 && low != 0x27 && low != 0x28 && low != 0x07 && (low & 0x1F) < 9) return 1;
    if (high != 0x98) return low == 0xEF || (low & 0x1F) >= 0x10 ? 4 : 0;
    if (low == 0x0B || low == 0x0C || low == 0x0D || low == 0x0E || low == 0x2C || low == 0x8E || low == 0x8F) return 2;
    if (low < 0x40) return 4;
    if (low == 0xEF) return 0;
    if (low == 0xCE || (low & 0x1F) >= 0x0F) return 4;
    return 0;
}

} // namespace

bool build_native_background(const world::RomData& rom, const game::Room& room,
                             std::span<const std::uint8_t> executed_image, std::span<const std::uint8_t> wram,
                             std::span<const NativeBackgroundAnimatedTile, 8> two_frame_tiles, bool dx_colours,
                             NativeBackground& out, std::string& error) {
    error.clear();
    if (!rom.loaded()) {
        error = "native background needs a loaded base ROM";
        return false;
    }
    if (executed_image.size() != kBaseImageSize && executed_image.size() != kDxImageSize) {
        error = std::format("verified executed image must be 256 KiB base or 1024 KiB DX, got {} bytes",
                            executed_image.size());
        return false;
    }
    const bool dx_image = executed_image.size() == kDxImageSize;
    if (dx_colours && !dx_image) {
        error = "DX colours require the verified 1024 KiB executed DX image";
        return false;
    }
    if (room.map >= world::kMapCount) {
        error = std::format("live room names map ${:02x}, but the ROM defines maps $00-$0f", room.map);
        return false;
    }
    const auto metatiles = rom.metatiles(room.map);
    if (metatiles.empty()) {
        error = std::format("map ${:02x} has no decoded metatile table", room.map);
        return false;
    }
    if (metatiles.size() != rom.header(room.map).metatile_count) {
        error = std::format("map ${:02x}'s decoded metatile count {} disagrees with header count {}", room.map,
                            metatiles.size(), rom.header(room.map).metatile_count);
        return false;
    }

    NativeBackground built;
    built.dx_colours = dx_colours;
    if (!build_tile_atlas(rom, room, executed_image, wram, two_frame_tiles, dx_image, built.tile_atlas, error))
        return false;
    std::span<const std::uint8_t> art_metatiles;
    if (!executed_metatiles(rom, room.map, executed_image, art_metatiles, error)) return false;

    std::span<const std::uint8_t> attributes;
    if (dx_colours) {
        if (wram.size() <= kDxPaletteSelectorOffset) {
            error = std::format("direct WRAM has {} bytes, too few for live DX selectors $dc00/$dc02", wram.size());
            return false;
        }
        if (room.x > 0x0F || room.y > 0x0F) {
            error = std::format("DX room ({},{}) cannot form the patch's one-byte scene id", room.x, room.y);
            return false;
        }
        built.attribute_selector          = wram[kDxAttributeSelectorOffset];
        built.background_palette_selector = wram[kDxPaletteSelectorOffset];

        const unsigned page = kDxAttributePageBias + built.attribute_selector;
        if (page < 0x40 || page >= 0x80) {
            error = std::format("live DX attribute selector ${:02x} resolves to page ${:02x}, "
                                "outside bank $12",
                                built.attribute_selector, page);
            return false;
        }
        if (!image_bytes(executed_image, kDxBackgroundAttributeBank, static_cast<std::uint16_t>(page << 8), 256,
                         attributes)) {
            error = std::format("executed image has {} bytes, too few for DX attribute selector "
                                "${:02x} at bank $12:${:02x}00",
                                executed_image.size(), built.attribute_selector, page);
            return false;
        }
        if (!fill_dx_palette(executed_image, built.background_palette_selector, built.palette_rgb, error)) return false;
    } else {
        if (wram.size() <= kDmgBgPaletteOffset) {
            error = std::format("direct WRAM has {} bytes, too few for wVideoBGP at $c0aa", wram.size());
            return false;
        }
        fill_dmg_palette(built.palette_rgb, wram[kDmgBgPaletteOffset]);
    }

    if (dx_colours && room.scroll_direction != 0) {
        error = std::format("native DX background requires a settled room, but scroll direction ${:02x} is active",
                            room.scroll_direction);
        return false;
    }
    if (dx_colours && wram.size() <= kBackgroundDrawYOffset) {
        error = std::format("direct WRAM has {} bytes, too few for background draw position $c342/$c343", wram.size());
        return false;
    }
    const std::uint8_t draw_x = dx_colours ? wram[kBackgroundDrawXOffset] : 0;
    const std::uint8_t draw_y = dx_colours ? wram[kBackgroundDrawYOffset] : 0;
    if (draw_x >= 32 || draw_y >= 32) {
        error = std::format("background draw origin ({},{}) is outside the 32x32 tilemap", draw_x, draw_y);
        return false;
    }
    const std::uint8_t scene = static_cast<std::uint8_t>((room.x << 4) | (room.y & 0x0F));

    built.art.resize(static_cast<std::size_t>(world::kRoomW) * world::kRoomH);
    int unresolved_two_frame_quadrants = 0;
    for (int cell = 0; cell < world::kRoomW * world::kRoomH; ++cell) {
        const std::uint8_t source = room.tiles[static_cast<std::size_t>(cell)];
        if (source >= metatiles.size()) {
            error = std::format("live room map ${:02x} cell {} references metatile ${:02x}, but "
                                "the ROM table has {} entries",
                                room.map, cell, source, metatiles.size());
            return false;
        }

        world::CellArt& cell_art = built.art[static_cast<std::size_t>(cell)];
        for (int quadrant = 0; quadrant < 4; ++quadrant) {
            const std::size_t quadrant_index = static_cast<std::size_t>(quadrant);
            const std::size_t metatile_offset =
                static_cast<std::size_t>(source) * world::kMetatileSize + quadrant_index;
            const std::uint8_t tile = art_metatiles[metatile_offset];
            if (tile < kAnimatedTileFirst && !two_frame_tiles[tile].valid) ++unresolved_two_frame_quadrants;
            const std::uint8_t raw = dx_colours ? attributes[tile] : 0;
            std::uint8_t attr      = raw;
            const auto page        = static_cast<std::uint8_t>(kDxAttributePageBias + built.attribute_selector);
            if (raw >= 8)
                attr = resolve_dx_attribute(page, scene, tile, background_address(draw_x, draw_y, cell, quadrant));
            auto& sub   = cell_art.sub[quadrant_index];
            sub.tile    = tile;
            sub.palette = attr;
            sub.flip_x  = false;
            sub.flip_y  = false;
        }
    }
    if (unresolved_two_frame_quadrants != 0) {
        error = std::format("native BG exactness unavailable: {}/{} room quadrants reference two-frame source "
                            "tiles $00-$07 whose current presentation requires tile-copy provenance",
                            unresolved_two_frame_quadrants, world::kRoomW * world::kRoomH * 4);
        return false;
    }

    out = std::move(built);
    return true;
}

} // namespace ffa::app
