#include "world/rom_data.h"

#include <format>

#include "core/sha1.h"
#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr std::size_t kBankSize        = 0x4000;
constexpr int kMapHeaderBank           = 0x08;
constexpr std::uint16_t kMapHeaderAddr = 0x4000;
constexpr int kMapHeaderSize           = 11;
constexpr const char* kBaseRomSha1     = "8b93c55ee2660c60cf86dd70058f96ace98782c8";

// Template-encoded maps. Offsets into the room table, from loadRoomMetaTilesTemplated
// (bank00:$255d) — mirrored from tools/extract/ffa_rom.py, which is the verified reference.
constexpr int kTemplateTableOffset            = 0x1A;
constexpr int kTemplateDoorBytes              = 4;
constexpr int kTemplateDoorValues             = 6; // room_addr + 6: the door metatile table
constexpr std::uint16_t kDoorMetatileLocation = 0x221D;
constexpr std::uint16_t kRoomTilesAddr        = 0xC350;
constexpr int kRoomTiles                      = kRoomW * kRoomH;

std::size_t offset_of(int bank, std::uint16_t addr) {
    return addr < 0x4000 ? addr : bank * kBankSize + (addr - 0x4000);
}

} // namespace

bool RomData::load(std::span<const std::uint8_t> rom, std::string& error) {
    loaded_ = false;
    if (rom.size() != 256 * 1024) {
        error = std::format("expected a 256 KiB ROM, got {} bytes", rom.size());
        return false;
    }
    const std::string digest = to_hex(sha1(rom));
    if (digest != kBaseRomSha1) {
        error = std::format("ROM sha1 {} is not the supported image — these addresses would decode confident "
                            "nonsense for it",
                            digest);
        return false;
    }
    rom_.assign(rom.begin(), rom.end());

    auto u8  = [&](int bank, std::uint16_t addr) { return rom_[offset_of(bank, addr)]; };
    auto u16 = [&](int bank, std::uint16_t addr) {
        const std::size_t o = offset_of(bank, addr);
        return static_cast<std::uint16_t>(rom_[o] | rom_[o + 1] << 8);
    };

    for (int i = 0; i < kMapCount; ++i) {
        const auto addr = static_cast<std::uint16_t>(kMapHeaderAddr + i * kMapHeaderSize);
        MapHeader h;
        h.index = i;
        // `dw gfx - ($4000 * (BANK(gfx) - $0b))`: bank 0B keeps its address, bank 0C has $4000
        // subtracted and so lands BELOW $4000.
        const std::uint16_t raw = u16(kMapHeaderBank, addr);
        if (raw < 0x4000) {
            h.gfx_bank = 0x0C;
            h.gfx_addr = static_cast<std::uint16_t>(raw + 0x4000);
        } else {
            h.gfx_bank = 0x0B;
            h.gfx_addr = raw;
        }
        h.metatile_addr  = u16(kMapHeaderBank, static_cast<std::uint16_t>(addr + 3));
        h.metatile_count = u8(kMapHeaderBank, static_cast<std::uint16_t>(addr + 5));
        h.room_bank      = u8(kMapHeaderBank, static_cast<std::uint16_t>(addr + 6));
        h.room_addr      = u16(kMapHeaderBank, static_cast<std::uint16_t>(addr + 7));
        headers_[i]      = h;

        if (h.metatile_count == 0) {
            error = std::format("map {:#04x} declares 0 metatiles", i);
            return false;
        }
        auto& table = metatiles_[i];
        table.clear();
        table.reserve(h.metatile_count);
        for (int m = 0; m < h.metatile_count; ++m) {
            const std::size_t o =
                offset_of(kMapHeaderBank, static_cast<std::uint16_t>(h.metatile_addr + m * kMetatileSize));
            if (o + kMetatileSize > rom_.size()) {
                error = std::format("metatile {} of map {:#04x} runs past the ROM", m, i);
                return false;
            }
            Metatile mt;
            mt.tiles  = {rom_[o], rom_[o + 1], rom_[o + 2], rom_[o + 3]};
            mt.attr_a = rom_[o + 4];
            mt.attr_b = rom_[o + 5];
            table.push_back(mt);
        }

        // The room pointer table. A map whose grid does not decode is left `valid = false` rather
        // than defaulted to 1x1: a caller asking for room (3,2) of such a map must get an error
        // naming the map, not an out-of-range answer about a map that "has one room".
        MapRooms r;
        r.encoding         = u8(h.room_bank, h.room_addr);
        r.rle_size         = u8(h.room_bank, static_cast<std::uint16_t>(h.room_addr + 1));
        r.height           = u8(h.room_bank, static_cast<std::uint16_t>(h.room_addr + 2));
        r.width            = u8(h.room_bank, static_cast<std::uint16_t>(h.room_addr + 3));
        const bool grid_ok = r.width >= 1 && r.width <= 32 && r.height >= 1 && r.height <= 32;
        const bool rle_ok  = r.encoding != 0 || (r.rle_size >= 2 && r.rle_size <= 16);
        if (grid_ok && rle_ok) {
            const int n = r.width * r.height;
            r.tile_ptrs.reserve(n);
            for (int k = 0; k < n; ++k) {
                r.tile_ptrs.push_back(u16(h.room_bank, static_cast<std::uint16_t>(h.room_addr + 4 + k * 4 + 2)));
            }
            r.valid = true;
        } else {
            lucent::warn("world",
                         "map {:#04x} reports a {}x{} room grid with RLE run {} — not credible, so "
                         "its room grids are UNAVAILABLE rather than wrong",
                         i, r.width, r.height, r.rle_size);
        }
        rooms_[i] = std::move(r);
    }

    loaded_ = true;
    lucent::info("world", "ROM data: {} map headers, {} metatiles total", kMapCount, [&] {
        std::size_t n = 0;
        for (const auto& t : metatiles_) n += t.size();
        return n;
    }());
    return true;
}

std::span<const Metatile> RomData::metatiles(int map) const {
    if (!loaded_ || map < 0 || map >= kMapCount) return {};
    return metatiles_[map];
}

namespace {

// The RLE macro (src/include/macros.inc): a byte with bit 7 set expands to `value & $7f` repeated
// rle_size times, anything else is one literal.
bool expand_rle(std::span<const std::uint8_t> rom, int bank, std::uint16_t addr, int rle_size,
                std::vector<std::uint8_t>& out, std::string& error) {
    out.clear();
    std::uint16_t cursor = addr;
    while (static_cast<int>(out.size()) < kRoomTiles) {
        if (cursor >= 0x8000) {
            error = std::format("room data at {:02x}:{:04x} ran past the end of the bank", bank, addr);
            return false;
        }
        const std::size_t o = offset_of(bank, cursor);
        if (o >= rom.size()) {
            error = std::format("room data at {:02x}:{:04x} runs past the ROM", bank, addr);
            return false;
        }
        const std::uint8_t b = rom[o];
        ++cursor;
        if (b & 0x80) {
            out.insert(out.end(), static_cast<std::size_t>(rle_size), static_cast<std::uint8_t>(b & 0x7F));
        } else {
            out.push_back(b);
        }
    }
    // A run may overshoot the last row; that is normal in the source data. Truncating is right,
    // and it is the only case where a short read would be masked — so the short case errors above.
    out.resize(kRoomTiles);
    return true;
}

} // namespace

// The header says what this answers and why it lives here; the body is the neighbour's grid, the
// metatile the step would arrive on, and that metatile's own attribute word.
bool RomData::far_side_open(int map, int rx, int ry, int d, int e, int dir) const {
    const int mrow = d / 2, mcol = e / 2;
    int nx = rx, ny = ry, cell;
    switch (dir) {
    case 0:
        nx += 1;
        cell = mrow * 10 + 0;
        break; // east  -> their column 0
    case 1:
        nx -= 1;
        cell = mrow * 10 + 9;
        break; // west  -> their column 9
    case 2:
        ny -= 1;
        cell = 7 * 10 + mcol;
        break; // north -> their row 7
    default:
        ny += 1;
        cell = 0 * 10 + mcol;
        break; // south -> their row 0
    }
    if (nx < 0 || ny < 0 || mrow < 0 || mrow > 7 || mcol < 0 || mcol > 9) return false;

    const std::uint32_t key =
        static_cast<std::uint32_t>(map) << 16 | static_cast<std::uint32_t>(nx) << 8 | static_cast<std::uint32_t>(ny);
    auto it = neighbour_cache_.find(key);
    if (it == neighbour_cache_.end()) {
        std::string err;
        // A room off the edge of the map decodes to nothing, and that is the right answer. The empty
        // vector is cached so it is not re-attempted every frame of a run that keeps asking.
        it = neighbour_cache_.emplace(key, room_grid(map, nx, ny, err)).first;
    }
    if (it->second.size() != 80) return false;

    const auto mts         = metatiles(map);
    const std::uint8_t mti = it->second[static_cast<std::size_t>(cell)];
    if (mti >= mts.size()) return false;
    // renders_as_floor() is (attr & $30) != 0 — walkable at least in part. A cell the far room also
    // calls door-dependent is a wall meeting a wall, which is not a way through.
    return mts[mti].renders_as_floor();
}

std::vector<std::uint8_t> RomData::room_grid(int map, int rx, int ry, std::string& error) const {
    if (!loaded_ || map < 0 || map >= kMapCount) {
        error = std::format("no ROM data for map {:#04x}", map);
        return {};
    }
    const MapHeader& h = headers_[map];
    const MapRooms& r  = rooms_[map];
    if (!r.valid) {
        error = std::format("map {:#04x}'s room table did not decode, so no grid can be given", map);
        return {};
    }
    if (rx < 0 || ry < 0 || rx >= r.width || ry >= r.height) {
        error = std::format("room ({},{}) is outside map {:#04x}'s {}x{} grid", rx, ry, map, r.width, r.height);
        return {};
    }
    const int slot = ry * r.width + rx;

    auto u8 = [&](int bank, std::uint16_t addr) -> std::uint8_t {
        const std::size_t o = offset_of(bank, addr);
        return o < rom_.size() ? rom_[o] : 0;
    };
    auto u16 = [&](int bank, std::uint16_t addr) -> std::uint16_t {
        const std::size_t o = offset_of(bank, addr);
        return o + 1 < rom_.size() ? static_cast<std::uint16_t>(rom_[o] | rom_[o + 1] << 8) : 0;
    };

    std::vector<std::uint8_t> grid;
    if (r.encoding == 0) {
        if (!expand_rle(rom_, h.room_bank, r.tile_ptrs[slot], r.rle_size, grid, error)) return {};
        return grid;
    }

    // TEMPLATE-ENCODED. Several rooms share one RLE stream; each room then carries up to four door
    // bytes and a list of (value, packed row/col) overrides. loadRoomMetaTilesTemplated
    // (bank00:$255d).
    const std::uint16_t template_ptr = u16(h.room_bank, static_cast<std::uint16_t>(h.room_addr + 4));
    if (!expand_rle(rom_, h.room_bank, template_ptr, r.rle_size, grid, error)) return {};

    const std::uint16_t entry     = static_cast<std::uint16_t>(h.room_addr + 4 + kTemplateTableOffset + slot * 4);
    const std::uint16_t room_data = u16(h.room_bank, static_cast<std::uint16_t>(entry + 2));
    const std::uint16_t values    = static_cast<std::uint16_t>(h.room_addr + kTemplateDoorValues);

    // Doors BEFORE the overrides — an override may legitimately sit on a door cell and must win.
    for (int counter = 4; counter >= 1; --counter) {
        const int door_slot     = 4 - counter;
        const std::uint8_t door = u8(h.room_bank, static_cast<std::uint16_t>(room_data + door_slot));
        if (door & 0x80) continue; // open: the template's own metatiles stand
        const int idx             = ((door & 0x03) * 4 + door_slot) * 2;
        const std::uint8_t first  = u8(h.room_bank, static_cast<std::uint16_t>(values + idx));
        const std::uint8_t second = u8(h.room_bank, static_cast<std::uint16_t>(values + idx + 1));
        const std::size_t base    = kDoorMetatileLocation + static_cast<std::size_t>(counter - 1) * 8;
        if (base + 3 >= rom_.size()) continue;
        const int a = (rom_[base] | rom_[base + 1] << 8) - kRoomTilesAddr;
        const int b = (rom_[base + 2] | rom_[base + 3] << 8) - kRoomTilesAddr;
        if (a >= 0 && a < kRoomTiles) grid[a] = second;
        if (b >= 0 && b < kRoomTiles) grid[b] = first;
    }

    std::uint16_t ptr = static_cast<std::uint16_t>(room_data + kTemplateDoorBytes);
    for (int n = 0; n < kRoomTiles; ++n) { // bounded: a bad pointer stops, it does not run away
        const std::uint8_t value = u8(h.room_bank, ptr);
        if (value == 0xFF) break; // the decompiled loop's exact terminator
        const std::uint8_t packed = u8(h.room_bank, static_cast<std::uint16_t>(ptr + 1));
        ptr                       = static_cast<std::uint16_t>(ptr + 2);
        const int row = packed >> 4, col = packed & 0x0F;
        if (row >= kRoomH || col >= kRoomW) break;
        grid[row * kRoomW + col] = value;
    }
    return grid;
}

std::array<std::uint8_t, 64> RomData::tile_pixels(int map, int tile) const {
    std::array<std::uint8_t, 64> px{};
    if (!loaded_ || map < 0 || map >= kMapCount) return px;
    const MapHeader& h  = headers_[map];
    const std::size_t o = offset_of(h.gfx_bank, static_cast<std::uint16_t>(h.gfx_addr + tile * 16));
    if (o + 16 > rom_.size()) return px; // zeros, i.e. colour index 0, not garbage
    for (int y = 0; y < 8; ++y) {
        const std::uint8_t lo = rom_[o + y * 2], hi = rom_[o + y * 2 + 1];
        for (int x = 0; x < 8; ++x) {
            const int bit = 7 - x;
            px[y * 8 + x] = static_cast<std::uint8_t>(((lo >> bit) & 1) | (((hi >> bit) & 1) << 1));
        }
    }
    return px;
}

} // namespace ffa::world
