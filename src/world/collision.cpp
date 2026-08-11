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

// $19bc. Reached from three places, and E is the INCREMENTED E in all of them — the `inc E` at
// $19d9 (and at $19a8 on the other path) survives its push/pop pair, which is easy to miss.
Passability door_19bc(const DoorContext& door, std::uint8_t c, std::uint8_t d, std::uint8_t e1) {
    // $19bc-$19c1  ld A,C / rlca / xor A,D / and A,$01 / jr NZ,.jr_00_19ee
    // rlca rotates bit 7 into bit 0, so this is (C >> 7) XOR (D & 1).
    if ((((c >> 7) ^ d) & 1) != 0) return Passability::kBlocked;
    // $19c6-$19cc  inc E, then bit 0,C decides whether to keep it or step back two.
    // BYTE arithmetic, deliberately. E is a register: stepping back from column 0 wraps to 255,
    // which is what sends getRoomMetaTileAttributes down its bit-7 clamp branch. Computing this in
    // int would index a negative column instead of reproducing the wrap.
    const std::uint8_t e2 = static_cast<std::uint8_t>((c & 0x01) ? e1 + 1 : e1 - 1);
    // $19cd-$19d7  getRoomMetaTileAttributes / and $08. Z set (bit clear) = collision.
    return from_z((door.metatile_attr(d, e2) & 0x0008) == 0);
}

// $1991-$1a0a, the branch taken when a land cell's $30 pair is empty.
//
// ONLY THE ENCODING-0 CASE IS REAL HERE. getDoorStatus ($23b9) returns immediately with Z set and C
// untouched when wMapEncodingType is 0 (its first two instructions), so on those maps both calls
// fall straight through and the control flow is fully determined by C, D and E. On encoding-1 maps
// it banks in wMapTableBankNr, looks the cell up, and consults wDoorStates — none of which is read
// yet, so this declines rather than inventing an answer.
Passability door_path(const DoorContext& door, std::uint8_t d, std::uint8_t e) {
    if (door.encoding != 0 || !door.metatile_attr) return Passability::kDoorDependent;

    const std::uint8_t c = door.dir_flags;
    // $199a  first getDoorStatus returns Z, so .jr_00_19d8 is taken.
    // $19d9  inc E — and it sticks, because the pop at $19e2 restores the pushed (already
    //        incremented) DE. Every path below sees E+1.
    const std::uint8_t e1 = static_cast<std::uint8_t>(e + 1);
    // $19e4  second getDoorStatus also returns Z, so .jr_00_19f1 is taken.

    // $19f1-$19f7  a horizontal move (bit 0 = east, bit 1 = west) takes the other test entirely.
    if (c & 0x03) return door_19bc(door, c, d, e1);
    // $19f9  bit 0,E / jr NZ,.jr_00_19ee — a vertical move across an odd column is blocked.
    if (e1 & 1) return Passability::kBlocked;
    // $19fd-$1a0a  res 7,C (unused after this), then the same single-metatile $08 test.
    return from_z((door.metatile_attr(d, e1) & 0x0008) == 0);
}

}  // namespace

Passability tile_collision(std::uint8_t mode, std::uint16_t attr, std::uint8_t d, std::uint8_t e,
                           const DoorContext* door) {
    switch (mode & kModeMask) {           // $1911 and A,$07
        // $192f: `xor A,A / inc A` leaves A=1 and Z CLEAR, i.e. no collision. Mode 0 passes
        // everything — it is not "no mode set", it is a real branch that ignores the terrain.
        case 0:
            return Passability::kPassable;
        case 1:                           // $1929 .land
            if ((attr & 0x0030) == 0) {   // $1987-$198b  and $30, jr Z
                return door ? door_path(*door, d, e) : Passability::kDoorDependent;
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
