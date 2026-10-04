// FFA's tile-collision rule, transcribed from the ROM.
//
// THIS IS A REIMPLEMENTATION, NOT A MODEL FIT. Every branch below has an address beside it and
// corresponds to one branch of checkTileCollision (bank00:$190f). An earlier attempt fitted the
// rule to 7135 observed samples and stalled at 96.9% with rivals at 96% (issue #29); the reason
// was not an unknown coordinate origin — it was that the rule has a SECOND STAGE the fit had no
// term for. Both are read out of the disassembly here.
//
// ── how a caller reaches this ──────────────────────────────────────────────────────────────────
//
// getObjectPositionAndCollisionInfo (bank00:$0678) converts an object's pixel position to tile
// coordinates, and the disassembly's own header comment states the conversion:
//
//     D = (y / 8) - 2        E = (x / 8) - 1        B = the object's collision byte
//
// so the units below are 8-PIXEL TILES, not 16-pixel metatiles and not pixels. Each of the four
// call sites ($0716, $074b, $0783, $07ba) then adds a direction-specific `inc D` / `inc E` for the
// edge of the object being tested, and checkObjectTileCollisions adds one more `inc D` ($18c0).
// By the time control reaches checkTileCollision, D and E are final — which is why this function
// takes them already adjusted and does not try to re-derive them.
//
// checkObjectTileCollisions ($18c7-$18d4) then reads the attribute words of the two HORIZONTALLY
// ADJACENT metatiles at E and E+1 and ANDs them (HLandDE, $29b2). `attr` below is that AND, not a
// single metatile's word. A bit therefore survives only where BOTH metatiles allow it.
//
// ── the half-tile rule ─────────────────────────────────────────────────────────────────────────
//
// A metatile is 16 pixels and D/E count 8, so D&1 and E&1 select the QUADRANT within the metatile.
// The land and water branches both use that: their mask is not one bit but a pair, and when only
// one of the pair is set the game falls through to a parity test on the coordinates. That is what
// $10/$20 (land) and $40/$80 (water) actually encode — half-tile walkability, not a plain flag.
//
// ── the door path ──────────────────────────────────────────────────────────────────────────────
//
// When (attr & $30) is zero the game does not block: it runs $1991-$1a0a, which needs two things
// this file cannot derive from its own arguments — the C register the caller was holding, and the
// attributes of a DIFFERENT metatile than the one being tested. Supply a DoorContext and the branch
// is evaluated; supply nothing and kDoorDependent is returned as before. Both are honest; the
// second just declines to answer.
#pragma once

#include <cstdint>
#include <functional>

namespace ffa::world {

// What the door path reads that the terrain word does not carry.
//
// `dir_flags` IS THE C REGISTER, and it matters because $19f1 branches on its low two bits. C is
// popped at $06f3 and drives the movement dispatcher at $06fc — bit 0 east, bit 1 west, bit 2
// north, otherwise south — and nothing between there and here reloads BC, so "bit 0 or 1 of C" is
// literally "is this a horizontal move". Horizontal and vertical moves take different door tests.
// (Claim C027 called C "the object's direction byte" and was falsified for reading it as an enum:
// it is a bitfield, and bits 3, 4 and 7 carry other things — observed values include 6, 12 and
// $84. The direction bits are still the direction bits.)
struct DoorContext {
    // wMapEncodingType ($c3f8). Read it LIVE, not from the static map table: issue #36 committed a
    // wrong root cause built on the difference. (They do in fact agree — measured — but the branch
    // below is conditioned on what the game actually holds.)
    std::uint8_t encoding  = 0;
    std::uint8_t dir_flags = 0;
    // getRoomMetaTileAttributes (bank00:$16af): ONE metatile's attribute word from 8-pixel
    // coordinates. Not the AND of a pair — the door path deliberately looks at a single tile.
    std::function<std::uint16_t(int d, int e)> metatile_attr;

    // ROM bank 0, for the door-location table at $221d. Only encoding-1 maps consult it; leave it
    // unset and those keep declining instead of guessing.
    std::function<std::uint8_t(std::uint16_t addr)> rom_byte;
};

// doorMetatileLocation (bank00:$221d) — 8 records of 8 bytes. The first four bytes of each are
// pointers the collision path does not use; the last four are TWO (x, y) metatile pairs, which is
// why checkMovingInPossibleDoorLocation starts at $2221 rather than $221d.
inline constexpr std::uint16_t kDoorTable = 0x2221;
inline constexpr int kDoorSlots = 8, kDoorStride = 8;

// The low 3 bits of an object's collision byte (object struct offset $02), dispatched at
// $1911-$1929.
//
// THE MODE IS A THREE-BIT FIELD, NOT AN ENUM, and reading it that way makes the dispatch table
// stop looking arbitrary. The disassembly's own memory map (src/memory.asm, "02: Collision flags")
// names two of the three bits:
//
//     bit 0 ($01)   blocked by walls
//     bit 1 ($02)   NOT named there — but mode 3 is bit0|bit1 and the ROM labels its branch
//                   ".air", so this reads as "flies"
//     bit 2 ($04)   walk on water (and not on land)
//
// which accounts for all eight branches:
//
//     0  ---   passes everything ($192f: xor A / inc A, Z clear)
//     1  W--   .land ($1929) — the two-stage terrain rule
//     2  -F-   mask $100 ($1921 -> $194c)
//     3  WF-   .air ($1919), mask $400
//     4  --A   mask $200 ($191d -> $1941)
//     5  W-A   .water ($1925) — the two-stage water rule
//     6  -FA   blocked ($192b, falls past every cp)
//     7  WFA   blocked
//
// STATUS: the meanings of bits 0 and 2 are the disassembly's own, the reading of bit 1 is
// INFERENCE from the ".air" label and the mask layout, and none of it is measured. Real play has
// produced only modes 0 and 1, over two independent samples:
//
//     tests/fixtures      494 calls by any object — mode 0: 152, mode 1: 342 (player: all mode 1)
//     200k dx.state run  1163 calls by any object — mode 1: 1163
//
// So six of the eight branches, WATER INCLUDED, are transcribed against no evidence whatsoever,
// and the collision gate's "0 disagreements" is a statement about land movement. To confirm bit 1,
// find an object whose collision byte has it set and check it crosses a cell whose attribute word
// has $400 but not $30; for water, an object with bit 2 over a $c0 cell.
inline constexpr std::uint8_t kModeMask = 0x07;

// ── the ORIGIN: an object's pixel position to the 8-pixel tile D and E ─────────────────────────
//
// getObjectPositionAndCollisionInfo (bank00:$0678), transcribed from the listing and nothing else:
//
//     ld BC,$04 / add HL,BC      ; HL = object + 4
//     ld A,[HL+] / ld D,A        ; D = y  (struct offset $04)
//     ld E,[HL]                  ; E = x  (struct offset $05)
//     ...
//     srl D x3 / dec D / dec D   ; $0685-$068c  D = (y / 8) - 2
//     srl E x3 / dec E           ; $068d-$0693  E = (x / 8) - 1
//
// ONE owner for that conversion, because it used to be written out twice — in
// src/probe/collision_check.cpp and again in src/probe/explorer.cpp — and a fitted constant is
// exactly the kind of thing that survives a copy. Issue #27 is the record of the fit that must not
// be repeated: an offset of (+16,+0) put 5 of 5 standing entities on walkable terrain, which looked
// like a result and was noise (type 5 covers 46% of those cells, so five points landing there by
// chance has probability 0.021, and 25 candidate offsets give a 41% chance that one scores 5/5).
// The value did not come from a search. It came from the three `dec`s at $068b-$068c.
//
// BYTE arithmetic, like the rest of this file: these are registers, so x < 8 wraps E to 255 rather
// than producing -1, and that wrap is load-bearing — it is what drives getRoomMetaTileAttributes
// ($16af) down its bit-7 clamp branch when a step leaves the room.
struct TileOrigin {
    std::uint8_t d = 0; // (y / 8) - 2
    std::uint8_t e = 0; // (x / 8) - 1
};
TileOrigin tile_origin(std::uint8_t x, std::uint8_t y);

enum class Passability : std::uint8_t {
    kBlocked,
    kPassable,
    // Land, with (attr & $30) == 0. The game does NOT simply block: it branches to a getDoorStatus
    // path ($1991-$1a0a) that can still let the object through, and that path reads live room
    // state this function is not given. Returning kBlocked here would be a fabricated answer, so
    // the ambiguity is returned instead and the caller must say what it does with it.
    kDoorDependent,
};

// `attr`  the AND of the two adjacent metatile attribute words (see above), NOT one metatile's.
// `mode`  the object's collision byte; only the low 3 bits are used.
// `d`,`e` tile coordinates in 8-pixel units, already adjusted by the caller and by
//         checkObjectTileCollisions' `inc D`.
// `door`  optional. Without it, a land cell with (attr & $30) == 0 returns kDoorDependent. With it,
//         both encodings are evaluated. kDoorDependent still comes back for the one path that is
//         not transcribed: when getDoorStatus reports "not a door location" on an encoding-1 map,
//         the game falls into $199c rather than the branch modelled here.
Passability tile_collision(std::uint8_t mode, std::uint16_t attr, std::uint8_t d, std::uint8_t e,
                           const DoorContext* door = nullptr);

// How a SINGLE metatile behaves for a land object, ignoring the AND with its neighbour. This is
// the shape of the rule, useful for classifying the ROM's tables and for the renderer.
enum class LandClass : std::uint8_t {
    kOpen,          // $30: passable at every quadrant
    kHalfParity,    // $10 or $20 alone: passable only where (D & E) is odd — see tile_collision
    kDoorDependent, // $00: getDoorStatus decides
};

LandClass land_class(std::uint16_t attr);

} // namespace ffa::world
