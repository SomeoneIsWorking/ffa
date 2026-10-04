// The parts of the ROM the renderer needs, read in C++.
//
// tools/extract/ffa_rom.py is the reference implementation and the one that is verified against the
// running game; this mirrors the subset the diorama needs at runtime. The two are kept honest by
// tests/world_tests.cpp, which checks this against values the Python pipeline established.
//
// Map headers, metatile attributes, ROOM GRIDS and TILE PIXELS.
//
// The grids and the pixels were left out for a long time on the grounds that the renderer reads the
// live room out of guest WRAM, which is verified and is correct even for a room the game rewrote
// after loading. That is still the right source for a room the player is STANDING IN. It is the
// only possible source for no other room, and "the diorama can only draw where the machine already
// is" turned out to be the thing blocking every picture of a place nobody had walked to.
#pragma once

#include <array>
#include <cstdint>
#include <map>
#include <span>
#include <string>
#include <vector>

namespace ffa::world {

inline constexpr int kMapCount = 16;

// A room, in metatiles. Defined here rather than in diorama_mesh.h because the ROOM DECODER needs
// it and the mesh builder is a layer above; diorama_mesh.h includes this header and uses these.
inline constexpr int kRoomW        = 10;
inline constexpr int kRoomH        = 8;
inline constexpr int kMetatileSize = 6;

// Movement modes, from checkTileCollision (bank00:$190f), whose branches the disassembly names.
// The mode is the low 3 bits of an OBJECT's collision byte; each selects a mask applied to the
// TILE attribute word.
enum class Mode : std::uint8_t { kLand = 1, kAir = 3, kWater = 5 };

inline constexpr std::uint16_t kMaskLand  = 0x0030;
inline constexpr std::uint16_t kMaskWater = 0x00C0;
inline constexpr std::uint16_t kMaskAir   = 0x0400;

struct Metatile {
    std::array<std::uint8_t, 4> tiles{}; // top-left, top-right, bottom-left, bottom-right
    std::uint8_t attr_a = 0;
    std::uint8_t attr_b = 0;

    std::uint16_t word() const { return static_cast<std::uint16_t>(attr_a | (attr_b << 8)); }
    bool passable(std::uint16_t mask) const { return (word() & mask) != 0; }

    // FIRST STAGE ONLY, and deliberately so — this is a RENDERING question, not the game's rule.
    //
    // The real predicate is positional and lives in world/collision.h: the land mask is a PAIR of
    // bits, and a cell with only one of them set is passable in half its quadrants (bank00:$1a0b),
    // while a cell with neither is decided by getDoorStatus rather than simply blocked. Neither
    // answer is a property of a metatile on its own, and the diorama needs a per-metatile one to
    // choose a height with.
    //
    // The judgement made here: a half-passable cell renders as floor (you can stand in part of
    // it) and a door-dependent cell renders as an obstacle (it is scenery until a door opens).
    // Over the ROM's own tables that covers 123 of 1864 metatiles in the first case and 1040 in
    // the second — measured by `python3 tools/collision_classes.py`, which re-derives it from the
    // player's own image rather than restating a number from a comment.
    //
    // Do NOT reach for this to decide where an object may move. Call tile_collision().
    bool renders_as_floor() const { return passable(kMaskLand); }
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
    bool low_obstacle() const { return !renders_as_floor() && flyable(); }
};

// The room pointer table: `db encoding, rle_size, height, width` then width*height pairs of
// (script pointer, tile pointer).
//
// HEIGHT COMES BEFORE WIDTH. loadMap (bank00:$272b) stores the third byte to wMapHeight and the
// fourth to wMapWidth; both maps this was first read against were square, which hid it.
struct MapRooms {
    std::uint8_t encoding = 0; // 0 = RLE, 1 = template (wMapEncodingType)
    std::uint8_t rle_size = 0; // how many cells a $80-flagged byte expands to
    std::uint8_t width    = 0; // in rooms
    std::uint8_t height   = 0;
    std::vector<std::uint16_t> tile_ptrs; // for templates, the ROOM ENTRY pointer
    bool valid = false;                   // false when the header did not decode; never half-populated
};

struct MapHeader {
    int index                   = 0;
    std::uint8_t gfx_bank       = 0;
    std::uint16_t gfx_addr      = 0;
    std::uint16_t metatile_addr = 0;
    std::uint8_t metatile_count = 0;
    std::uint8_t room_bank      = 0;
    std::uint16_t room_addr     = 0;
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

    const MapRooms& rooms(int map) const { return rooms_[map]; }

    // One room's 80 metatile indices, decoded from the ROM. Empty with `error` filled rather than
    // a partial grid: a half-decoded room renders as a plausible picture of nothing.
    //
    // This is the STATIC room, i.e. what loadMap would put in wRoomTiles before anything else ran.
    // Scripts and events rewrite cells afterwards (re-frontier step room-overlays), so for the room
    // the player is in, the live wRoomTiles is still the better source. This is for the other 99%.
    std::vector<std::uint8_t> room_grid(int map, int rx, int ry, std::string& error) const;

    // DOES THE TERRAIN CONTINUE ACROSS THIS BOUNDARY? The neighbouring room's grid, decoded from the
    // ROM and cached per (map, room).
    //
    // `d` and `e` are the 8-PIXEL coordinates of the cell the player would step onto — the same
    // coordinates checkObjectTileCollisions ($18c0) evaluates, NOT the metatile cell they sit in. `dir`
    // is in the dispatcher's own order (bank00:$06fc): 0 east, 1 west, 2 north, 3 south.
    //
    // A room is 10x8 metatiles, so the metatile is (d/2, e/2) and crossing an edge lands on the
    // OPPOSITE edge's row or column with the other axis preserved. False when there is no such room,
    // when it does not decode, or when the cell over there is not walkable — and "does not decode" is
    // the RIGHT answer for a room off the edge of the map: there is no terrain to continue into.
    //
    // WHY IT IS HERE and not in the planner that asks: it is a fact about the ROM's room data, it is
    // the sibling of room_grid above, and the cache belongs with the thing it caches. It replaced a
    // guess about where doorways sit in the middle of a wall — which is an INTERIOR's geometry — and
    // that guess is why the explorer could not walk to a cell it was willing to aim at.
    bool far_side_open(int map, int rx, int ry, int d, int e, int dir) const;

    // One 8x8 tile of a map's graphics as 64 colour indices 0..3. `tile` indexes the map's own
    // graphics set, which is what a Metatile's `tiles` hold — NOT a VRAM slot. The two differ:
    // the game copies tiles into VRAM through a first-use allocator, so ROM tile $42 can land in
    // slot $80. Feeding a VRAM slot in here draws the HUD font on the terrain.
    std::array<std::uint8_t, 64> tile_pixels(int map, int tile) const;

  private:
    std::vector<std::uint8_t> rom_;
    std::array<MapHeader, kMapCount> headers_{};
    std::array<MapRooms, kMapCount> rooms_{};
    std::array<std::vector<Metatile>, kMapCount> metatiles_{};
    // Neighbouring room grids, keyed (map << 16) | (room_x << 8) | room_y. Mutable because this is
    // a cache of ROM data, not state of its own.
    mutable std::map<std::uint32_t, std::vector<std::uint8_t>> neighbour_cache_;
    bool loaded_ = false;
};

} // namespace ffa::world
