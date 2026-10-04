#include "world/collision.h"

namespace ffa::world {
namespace {

// `bit 0, A` sets Z when bit 0 is CLEAR, and the routine's own header says "Return: Z = collision".
// So an odd value means passable. Written once rather than inline at each of the four sites,
// because getting the polarity backwards in one of them is exactly the bug this rule invites.
Passability parity(std::uint8_t v) { return (v & 1) ? Passability::kPassable : Passability::kBlocked; }

Passability from_z(bool z_set) {
    // Z set = collision.
    return z_set ? Passability::kBlocked : Passability::kPassable;
}

// A single-mask branch: `ld DE,mask / call HLandDE` leaves Z set when the AND is zero.
Passability masked(std::uint16_t attr, std::uint16_t mask) { return from_z((attr & mask) == 0); }

// call_00_1a0b ($1a0b) — the land rule's second stage, reached only when (attr & $30) != 0.
Passability land_second_stage(std::uint16_t attr, std::uint8_t d, std::uint8_t e) {
    if ((attr & 0x0020) == 0) { // $1a14 jr Z,.jr_00_1a28 — so only $10 is set
        return parity(d & e);   // $1a29-$1a2b  ld A,D / and A,E / bit 0,A
    }
    if ((attr & 0x0010) != 0) {        // $1a19-$1a1f  test $10, ret NZ
        return Passability::kPassable; // both bits: open
    }
    return parity(static_cast<std::uint8_t>(d + 1) & e); // $1a20-$1a23  inc D / and A,E / bit 0,A
}

// .water ($1957). Same two-stage shape as land, but the parity test is on D alone — water is
// half-tiled in Y only, where land is half-tiled in both axes.
Passability water(std::uint16_t attr, std::uint8_t d) {
    if ((attr & 0x00C0) == 0) { // $195b-$1961  and $c0, ret Z
        return Passability::kBlocked;
    }
    if ((attr & 0x0080) == 0) { // $1967-$196b  jr Z,.jr_00_197d — so only $40
        return parity(d);       // $197e  bit 0,D
    }
    if ((attr & 0x0040) != 0) { // $1970-$1976  test $40, ret NZ
        return Passability::kPassable;
    }
    return parity(static_cast<std::uint8_t>(d + 1)); // $1977-$1978  inc D / bit 0,D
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

// checkMovingInPossibleDoorLocation (bank00:$2385). Is this METATILE cell one of the eight door
// locations, and if so what does it leave in C?
//
// THE C REGISTER MEANS SOMETHING DIFFERENT ON THESE MAPS, and that is the whole reason encoding-1
// looked impenetrable. On encoding-0 getDoorStatus returns at its second instruction and C still
// holds the caller's DIRECTION bitfield. Here it is CLOBBERED: C is a rotating slot mask, 8 -> 4 ->
// 2 -> 1 -> 8 ..., with bit 7 set when it was the record's SECOND (x, y) pair that matched. So the
// `bit 0, C` / `bit 1, C` / `(C >> 7)` tests downstream at $19f1 and $19bc are reading a door slot
// on these maps and a heading on the others, from the same instructions.
//
// It also explains the C values a --trace turned up and nobody could account for: $81, $84 and $88
// are mask|bit7, not directions.
bool door_location(const DoorContext& door, std::uint8_t d_mt, std::uint8_t e_mt, std::uint8_t& c_out) {
    std::uint8_t c = 0x08;                 // $2385 ld C,$08
    for (int b = kDoorSlots; b > 0; --b) { // $2387 ld B,$08
        const std::uint16_t rec = static_cast<std::uint16_t>(kDoorTable + (kDoorSlots - b) * kDoorStride);
        // $238c-$2392: first pair, C as it stands.
        if (door.rom_byte(rec) == e_mt && door.rom_byte(rec + 1) == d_mt) {
            c_out = c;
            return true;
        }
        // $2395: set 7,C happens BEFORE the second pair is tested, and survives into the return.
        c = static_cast<std::uint8_t>(c | 0x80);
        if (door.rom_byte(rec + 2) == e_mt && door.rom_byte(rec + 3) == d_mt) {
            c_out = c;
            return true;
        }
        c                = static_cast<std::uint8_t>(c & 0x7F); // $23a4 res 7,C
        const bool carry = (c & 1) != 0;                        // $23a6 srl C
        c                = static_cast<std::uint8_t>(c >> 1);
        if (carry) c = 0x08; // $23aa the mask wraps rather than reaching 0
    }
    // NOT FOUND. Eight iterations of 8 -> 4 -> 2 -> 1 -> 8 land back on $08 exactly, so a miss
    // always leaves C=$08, and that is what the hardware hands back.
    //
    // NO CURRENT CALLER CAN OBSERVE IT — checked by mutation, which is why this note exists rather
    // than a claim that it matters. In $199c the second lookup either overwrites C or misses and
    // returns blocked without reading it, and the $19d8 branch is only reachable when the first
    // lookup HIT. Kept because it is what the routine does, and because the moment $199c's shape
    // changes it stops being unobservable. Do not delete it as dead.
    c_out = c;
    return false; // $23af xor A / inc A -> Z clear
}

// getDoorStatus (bank00:$23b9). Returns whether this is a door location; `c` is updated when the
// map's encoding makes the callee overwrite it.
//
// B, the door's own value, is deliberately NOT modelled. getDoorStatus computes it from wDoorStates
// and wRoomTileDataPointer ($23d3-$23e2), but NOTHING in checkTileCollision's door branch reads B —
// every test downstream is on C, D and E. Modelling it would mean binding two more symbols to
// produce a value that cannot change the verdict, so this returns the verdict only and says so.
bool door_status(const DoorContext& door, std::uint8_t d, std::uint8_t e, std::uint8_t& c) {
    if (door.encoding == 0) return true; // $23c0 ret Z, C untouched
    // $1992-$1994: the caller arithmetic-shifts D and E to METATILE coordinates before the call.
    return door_location(door, static_cast<std::uint8_t>(static_cast<std::int8_t>(d) >> 1),
                         static_cast<std::uint8_t>(static_cast<std::int8_t>(e) >> 1), c);
}

// $199c-$19ba — where control lands when the FIRST getDoorStatus says "not a door location".
//
// Only reachable on encoding-1 maps, because encoding-0 always returns Z. Unlike the main branch
// this one looks at the SINGLE metatile under (D, E) rather than the ANDed pair, and runs the
// ordinary half-tile second stage on it before considering doors at all.
//
// A PREDICTION FALLS OUT OF IT, and it is worth stating because it is checkable: a miss leaves C at
// $08, so `bit 3, C` at $19b8 always fires and this branch always ends at $19ee. Anything that
// survives to $19bc from here would mean the C model is wrong.
Passability door_199c(const DoorContext& door, std::uint8_t c, std::uint8_t d, std::uint8_t e) {
    // $199d-$19a6  getRoomMetaTileAttributes on ONE metatile, then call_00_1a0b. Z = collision.
    if (land_second_stage(door.metatile_attr(d, e), d, e) == Passability::kBlocked)
        return Passability::kBlocked; // $19a6 jr Z,.jr_00_19ee

    // $19a8  inc E, and it survives the push/pop pair at $19a9/$19b1 just as $19d9's does.
    const std::uint8_t e1 = static_cast<std::uint8_t>(e + 1);
    // $19ae  a second getDoorStatus; NOT a door location here either means blocked outright.
    if (!door_status(door, d, e1, c)) return Passability::kBlocked; // $19b2 jr NZ
    if (c & 0x04) return Passability::kBlocked;                     // $19b4 bit 2,C
    if (c & 0x08) return Passability::kBlocked;                     // $19b8 bit 3,C
    return door_19bc(door, c, d, e1);                               // falls through
}

// $1991-$1a0a, the branch taken when a land cell's $30 pair is empty. BOTH ENCODINGS.
//
// Encoding 0: getDoorStatus returns at its second instruction with Z set and C untouched, so both
// calls fall through and the flow is decided by the caller's direction bits in C.
// Encoding 1: getDoorStatus looks the METATILE cell up in the door table and REPLACES C with a slot
// mask, so the same downstream tests read something else entirely (see door_location).
//
// Both exits of the first getDoorStatus are transcribed now: Z takes $19d8 below, NZ takes $199c.
Passability door_path(const DoorContext& door, std::uint8_t d, std::uint8_t e) {
    if (!door.metatile_attr) return Passability::kDoorDependent;
    if (door.encoding != 0 && !door.rom_byte) return Passability::kDoorDependent;

    std::uint8_t c = door.dir_flags;
    // $1996  first getDoorStatus. On encoding-0 it returns Z with C untouched; on encoding-1 it may
    //        report "not a door location", and then $199a does NOT jump — control falls into $199c,
    //        a different path that tests the single LEFT metatile. That path is not transcribed, so
    //        say so rather than answer.
    if (!door_status(door, d, e, c)) return door_199c(door, c, d, e);

    // $19d9  inc E — and it sticks, because the pop at $19e2 restores the pushed (already
    //        incremented) DE. Every path below sees E+1.
    const std::uint8_t e1 = static_cast<std::uint8_t>(e + 1);
    // $19df  second getDoorStatus, on the incremented E.
    //
    // ITS EFFECT ON C IS THROWN AWAY. $19d8 pushes BC before the call and $19e3 pops it straight
    // back, so only the Z flag survives — C is still whatever the FIRST lookup left. The $199c
    // branch has no such push/pop pair and therefore does keep its second lookup's C, which is why
    // these two otherwise-identical-looking sequences need different handling. Getting this wrong
    // cost one disagreement on a real call: D=8 E=1 matches slot 2 (mask $02) on the first lookup
    // and misses on the second, so a shared C fell to $08 and blocked a move the game allowed.
    std::uint8_t discarded = c;
    if (!door_status(door, d, e1, discarded)) {
        // $19e6-$19ec: not a door location here, so only bits 0 and 1 of C can rescue it.
        if (c & 0x03) return door_19bc(door, c, d, e1);
        return Passability::kBlocked; // $19ee
    }

    // $19f1-$19f7  a horizontal move (bit 0 = east, bit 1 = west) takes the other test entirely.
    if (c & 0x03) return door_19bc(door, c, d, e1);
    // $19f9  bit 0,E / jr NZ,.jr_00_19ee — a vertical move across an odd column is blocked.
    if (e1 & 1) return Passability::kBlocked;
    // $19fd-$1a0a  res 7,C (unused after this), then the same single-metatile $08 test.
    return from_z((door.metatile_attr(d, e1) & 0x0008) == 0);
}

} // namespace

Passability tile_collision(std::uint8_t mode, std::uint16_t attr, std::uint8_t d, std::uint8_t e,
                           const DoorContext* door) {
    switch (mode & kModeMask) { // $1911 and A,$07
    // $192f: `xor A,A / inc A` leaves A=1 and Z CLEAR, i.e. no collision. Mode 0 passes
    // everything — it is not "no mode set", it is a real branch that ignores the terrain.
    case 0: return Passability::kPassable;
    case 1:                         // $1929 .land
        if ((attr & 0x0030) == 0) { // $1987-$198b  and $30, jr Z
            return door ? door_path(*door, d, e) : Passability::kDoorDependent;
        }
        return land_second_stage(attr, d, e);
    case 2: // $1921 -> $194c
        return masked(attr, 0x0100);
    case 3: // $1919 .air
        return masked(attr, 0x0400);
    case 4: // $191d -> $1941
        return masked(attr, 0x0200);
    case 5: // $1925 .water
        return water(attr, d);
    default:
        // $192b: modes 6 and 7 fall past every `cp` to `xor A,A / ret`, i.e. Z set, collision.
        // They are unreachable-looking but the ROM does define them, so they are transcribed
        // rather than asserted away.
        return Passability::kBlocked;
    }
}

// getObjectPositionAndCollisionInfo (bank00:$0678). The origin every coordinate chain starts from,
// and the thing issue #27 says must come from the guest rather than from a fit. See the header for
// the listing this is transcribed from and for why the arithmetic is on bytes.
TileOrigin tile_origin(std::uint8_t x, std::uint8_t y) {
    return TileOrigin{static_cast<std::uint8_t>((y >> 3) - 2), static_cast<std::uint8_t>((x >> 3) - 1)};
}

LandClass land_class(std::uint16_t attr) {
    const std::uint16_t bits = attr & 0x0030;
    if (bits == 0x0030) return LandClass::kOpen;
    if (bits == 0) return LandClass::kDoorDependent;
    return LandClass::kHalfParity;
}

} // namespace ffa::world
