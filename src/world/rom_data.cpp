#include "world/rom_data.h"

#include <format>

#include "core/sha1.h"
#include "lucent/log.h"

namespace ffa::world {
namespace {

constexpr std::size_t kBankSize = 0x4000;
constexpr int kMapHeaderBank = 0x08;
constexpr std::uint16_t kMapHeaderAddr = 0x4000;
constexpr int kMapHeaderSize = 11;
constexpr const char* kBaseRomSha1 = "8b93c55ee2660c60cf86dd70058f96ace98782c8";

std::size_t offset_of(int bank, std::uint16_t addr) {
    return addr < 0x4000 ? addr : bank * kBankSize + (addr - 0x4000);
}

}  // namespace

bool RomData::load(std::span<const std::uint8_t> rom, std::string& error) {
    loaded_ = false;
    if (rom.size() != 256 * 1024) {
        error = std::format("expected a 256 KiB ROM, got {} bytes", rom.size());
        return false;
    }
    const std::string digest = to_hex(sha1(rom));
    if (digest != kBaseRomSha1) {
        error = std::format(
            "ROM sha1 {} is not the supported image — these addresses would decode confident "
            "nonsense for it",
            digest);
        return false;
    }
    rom_.assign(rom.begin(), rom.end());

    auto u8 = [&](int bank, std::uint16_t addr) { return rom_[offset_of(bank, addr)]; };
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
        h.metatile_addr = u16(kMapHeaderBank, static_cast<std::uint16_t>(addr + 3));
        h.metatile_count = u8(kMapHeaderBank, static_cast<std::uint16_t>(addr + 5));
        h.room_bank = u8(kMapHeaderBank, static_cast<std::uint16_t>(addr + 6));
        h.room_addr = u16(kMapHeaderBank, static_cast<std::uint16_t>(addr + 7));
        headers_[i] = h;

        if (h.metatile_count == 0) {
            error = std::format("map {:#04x} declares 0 metatiles", i);
            return false;
        }
        auto& table = metatiles_[i];
        table.clear();
        table.reserve(h.metatile_count);
        for (int m = 0; m < h.metatile_count; ++m) {
            const std::size_t o =
                offset_of(kMapHeaderBank,
                          static_cast<std::uint16_t>(h.metatile_addr + m * kMetatileSize));
            if (o + kMetatileSize > rom_.size()) {
                error = std::format("metatile {} of map {:#04x} runs past the ROM", m, i);
                return false;
            }
            Metatile mt;
            mt.tiles = {rom_[o], rom_[o + 1], rom_[o + 2], rom_[o + 3]};
            mt.attr_a = rom_[o + 4];
            mt.attr_b = rom_[o + 5];
            table.push_back(mt);
        }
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

}  // namespace ffa::world
