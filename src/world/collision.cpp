#include "world/collision.h"

namespace ffa::world {
namespace {

// `bit 0, A` sets Z when bit 0 is CLEAR, and the routine's own header says "Return: Z = collision".
// So an odd value means passable. Written once rather than inline at each of the four sites,
// because getting the polarity backwards in one of them is exactly the bug this rule invites.
Passability parity(std::uint8_t v) {
    return (v & 1) ? Passability::kPassable : Passability::kBlocked;
}

Passability from_z(bool z_set) {
    // Z set = collision.
    return z_set ? Passability::kBlocked : Passability::kPassable;
}

// A single-mask branch: `ld DE,mask / call HLandDE` leaves Z set when the AND is zero.
Passability masked(std::uint16_t attr, std::uint16_t mask) {
    return from_z((attr & mask) == 0);
}

// call_00_1a0b ($1a0b) — the land rule's second stage, reached only when (attr & $30) != 0.
Passability land_second_stage(std::uint16_t attr, std::uint8_t d, std::uint8_t e) {
    if ((attr & 0x0020) == 0) {           // $1a14 jr Z,.jr_00_1a28 — so only $10 is set
        return parity(d & e);             // $1a29-$1a2b  ld A,D / and A,E / bit 0,A
    }
    if ((attr & 0x0010) != 0) {           // $1a19-$1a1f  test $10, ret NZ
        return Passability::kPassable;    // both bits: open
    }
    return parity(static_cast<std::uint8_t>(d + 1) & e);  // $1a20-$1a23  inc D / and A,E / bit 0,A
}

// .water ($1957). Same two-stage shape as land, but the parity test is on D alone — water is
// half-tiled in Y only, where land is half-tiled in both axes.
Passability water(std::uint16_t attr, std::uint8_t d) {
    if ((attr & 0x00C0) == 0) {           // $195b-$1961  and $c0, ret Z
        return Passability::kBlocked;
    }
    if ((attr & 0x0080) == 0) {           // $1967-$196b  jr Z,.jr_00_197d — so only $40
        return parity(d);                 // $197e  bit 0,D
    }
    if ((attr & 0x0040) != 0) {           // $1970-$1976  test $40, ret NZ
        return Passability::kPassable;
    }
    return parity(static_cast<std::uint8_t>(d + 1));      // $1977-$1978  inc D / bit 0,D
}

}  // namespace

Passability tile_collision(std::uint8_t mode, std::uint16_t attr, std::uint8_t d, std::uint8_t e) {
    switch (mode & kModeMask) {           // $1911 and A,$07
        // $192f: `xor A,A / inc A` leaves A=1 and Z CLEAR, i.e. no collision. Mode 0 passes
        // everything — it is not "no mode set", it is a real branch that ignores the terrain.
        case 0:
            return Passability::kPassable;
        case 1:                           // $1929 .land
            if ((attr & 0x0030) == 0) {   // $1987-$198b  and $30, jr Z
                return Passability::kDoorDependent;
            }
            return land_second_stage(attr, d, e);
        case 2:                           // $1921 -> $194c
            return masked(attr, 0x0100);
        case 3:                           // $1919 .air
            return masked(attr, 0x0400);
        case 4:                           // $191d -> $1941
            return masked(attr, 0x0200);
        case 5:                           // $1925 .water
            return water(attr, d);
        default:
            // $192b: modes 6 and 7 fall past every `cp` to `xor A,A / ret`, i.e. Z set, collision.
            // They are unreachable-looking but the ROM does define them, so they are transcribed
            // rather than asserted away.
            return Passability::kBlocked;
    }
}

LandClass land_class(std::uint16_t attr) {
    const std::uint16_t bits = attr & 0x0030;
    if (bits == 0x0030) return LandClass::kOpen;
    if (bits == 0) return LandClass::kDoorDependent;
    return LandClass::kHalfParity;
}

}  // namespace ffa::world
