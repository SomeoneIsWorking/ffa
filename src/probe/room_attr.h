// getRoomMetaTileAttributes (bank00:$16af), in one place.
//
// Two things need it — the collision gate, which asks what the game asked, and the explorer, which
// asks what would happen if it walked somewhere. They must resolve a metatile IDENTICALLY or a
// disagreement between them shows up as the RULE disagreeing with the game, which is the most
// expensive kind of wrong answer this project can produce. There were two copies of the clamp
// before this header and they had already started to drift.
#pragma once

#include <cstdint>
#include <span>

#include "game/state.h"
#include "world/rom_data.h"

namespace ffa::probe {

// The clamp is ASYMMETRIC, and that is the whole reason this is transcribed rather than replaced
// with std::clamp: a coordinate past the far edge is pulled to the far edge, but one that went
// NEGATIVE (and so wrapped, bit 7 set) is pulled to zero. The door path steps E backwards, so it
// reaches the wrapped case on real moves — a symmetric clamp is wrong exactly where it matters.
inline std::uint8_t clamp_axis(std::uint8_t v, std::uint8_t limit, std::uint8_t high) {
    if (v < limit) return v;              // $16b7 cp $14 / jr C  (and $16c6 cp $10 / jr C)
    if (v & 0x80) return 0;               // $16bb bit 7,E / jr NZ -> ld E,$00
    return high;                          // $16bf ld E,$13       (and $16ce ld D,$0f)
}

// -> the attribute word of the metatile covering the 8-pixel tile (d, e). ONE metatile, not the
// AND of a pair: callers that want the pair do the AND themselves, because the door path
// deliberately looks at a single tile.
inline std::uint16_t room_attr(const game::Room& room, std::span<const world::Metatile> mts,
                               std::uint8_t d, std::uint8_t e) {
    const int col = clamp_axis(e, 0x14, 0x13) >> 1;   // $16d6 srl E
    const int row = clamp_axis(d, 0x10, 0x0F) >> 1;   // $16d4 srl D
    const std::uint8_t index = room.tile_at(col, row);
    if (index >= mts.size()) return 0;    // an out-of-range index is blocking, never open
    return mts[index].word();
}

}  // namespace ffa::probe
