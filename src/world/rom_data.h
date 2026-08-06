// The parts of the ROM the renderer needs, read in C++.
//
// tools/extract/ffa_rom.py is the reference implementation and the one that is verified against the
// running game; this mirrors the subset the diorama needs at runtime. The two are kept honest by
// tests/world_tests.cpp, which checks this against values the Python pipeline established.
//
// Only what the renderer actually consumes lives here: map headers and metatile attributes. Room
// GRIDS are not decoded — the renderer reads the live room out of guest WRAM, which is already
// verified and is always correct even for a room the game rewrote after loading.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <vector>

namespace ffa::world {

inline constexpr int kMapCount = 16;
inline constexpr int kMetatileSize = 6;

// Movement modes, from checkTileCollision (bank00:$190f), whose branches the disassembly names.
// The mode is the low 3 bits of an OBJECT's collision byte; each selects a mask applied to the
// TILE attribute word.
enum class Mode : std::uint8_t { kLand = 1, kAir = 3, kWater = 5 };

inline constexpr std::uint16_t kMaskLand = 0x0030;
inline constexpr std::uint16_t kMaskWater = 0x00C0;
inline constexpr std::uint16_t kMaskAir = 0x0400;

struct Metatile {
    std::array<std::uint8_t, 4> tiles{};  // top-left, top-right, bottom-left, bottom-right
    std::uint8_t attr_a = 0;
    std::uint8_t attr_b = 0;

    std::uint16_t word() const {
        return static_cast<std::uint16_t>(attr_a | (attr_b << 8));
    }
    bool passable(std::uint16_t mask) const { return (word() & mask) != 0; }
    bool walkable() const { return passable(kMaskLand); }
    bool swimmable() const { return passable(kMaskWater); }
    bool flyable() const { return passable(kMaskAir); }

    // Whether a cell a land object cannot enter is a LOW obstacle or a TALL one. The game already
    // distinguishes them: a flying object passes over furniture, rocks and bushes but not over
    // walls, trees and cliffs, and that is the air mask. Checked against the running game — in the
    // house on map $03 every cell of the outer wall blocks air while the bed, table, pots, counter
    // and chairs do not; in the cave on map $0d the wall blocks air and the rocks do not.
    //
    // This is a real ROM flag, not authored data. It gives the diorama two heights instead of one,
    // which is why a table no longer stands as tall as the wall behind it — but it is still not a
    // per-metatile SHAPE, so a tree and a cliff remain the same box.
    bool low_obstacle() const { return !walkable() && flyable(); }
};

struct MapHeader {
    int index = 0;
    std::uint8_t gfx_bank = 0;
    std::uint16_t gfx_addr = 0;
    std::uint16_t metatile_addr = 0;
    std::uint8_t metatile_count = 0;
    std::uint8_t room_bank = 0;
    std::uint16_t room_addr = 0;
};

class RomData {
 public:
    // Returns false with `error` filled if the image is not the supported ROM. Nothing partial is
    // published: a failed load leaves the object unusable rather than half-populated.
    bool load(std::span<const std::uint8_t> rom, std::string& error);
    bool loaded() const { return loaded_; }

    const MapHeader& header(int map) const { return headers_[map]; }

    // Metatiles for one map. Empty span if the map index is out of range — callers must not paper
    // over that with a default-constructed Metatile, which would render as walkable void.
    std::span<const Metatile> metatiles(int map) const;

 private:
    std::vector<std::uint8_t> rom_;
    std::array<MapHeader, kMapCount> headers_{};
    std::array<std::vector<Metatile>, kMapCount> metatiles_{};
    bool loaded_ = false;
};

}  // namespace ffa::world
