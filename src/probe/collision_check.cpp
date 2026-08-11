#include "probe/collision_check.h"

#include "lucent/log.h"

#include <cstdlib>
#include <span>

namespace ffa::probe {
namespace {

// getRoomMetaTileAttributes (bank00:$16af) clamps before it divides, and the clamp is SIGNED-ish:
// a coordinate at or past the room edge is pulled to the far edge if bit 7 is set and to the near
// edge otherwise. Transcribed rather than replaced with std::clamp, because "past the end" and
// "negative" land on opposite edges and a symmetric clamp would quietly get one of them wrong.
std::uint8_t clamp_axis(std::uint8_t v, std::uint8_t limit, std::uint8_t high) {
    if (v < limit) return v;              // $16b7 cp $14 / jr C  (and $16c6 cp $10 / jr C)
    if (v & 0x80) return 0;               // $16bb bit 7,E / jr NZ -> ld E,$00
    return high;                          // $16bf ld E,$13       (and $16ce ld D,$0f)
}

// -> the attribute word of the metatile covering the 8-pixel tile (d, e).
std::uint16_t attr_at(const game::Room& room, std::span<const world::Metatile> mts,
                      std::uint8_t d, std::uint8_t e) {
    const std::uint8_t ce = clamp_axis(e, 0x14, 0x13);
    const std::uint8_t cd = clamp_axis(d, 0x10, 0x0F);
    const int col = ce >> 1;              // $16d6 srl E
    const int row = cd >> 1;              // $16d4 srl D
    const std::uint8_t index = room.tile_at(col, row);
    if (index >= mts.size()) return 0;    // an out-of-range index is blocking, never open
    return mts[index].word();
}

const char* class_name(world::LandClass c) {
    switch (c) {
        case world::LandClass::kOpen: return "open ($30)";
        case world::LandClass::kHalfParity: return "half-tile ($10/$20)";
        case world::LandClass::kDoorDependent: return "door-dependent ($00)";
    }
    return "?";
}

}  // namespace

bool CollisionCheck::bind(const world::RomData* rom) {
    if (rom == nullptr || !rom->loaded()) {
        lucent::error("probe",
                      "collision check needs the ROM's metatile attributes and did not get them — "
                      "CHECKING NOTHING");
        return false;
    }
    rom_ = rom;
    return true;
}

void CollisionCheck::observe(const game::Snapshot& s) {
    ++tally_.frames;
    const game::Snapshot prev = prev_;
    const bool had_prev = have_prev_;
    prev_ = s;
    have_prev_ = true;
    if (!had_prev) return;

    const auto& a = prev.player_entity();
    const auto& b = s.player_entity();
    if (!a.onscreen() || !b.onscreen() || prev.room.scroll_direction != 0 ||
        s.room.scroll_direction != 0) {
        ++tally_.skipped_unsettled;
        return;
    }
    if (prev.room.map != s.room.map || prev.room.x != s.room.x || prev.room.y != s.room.y) {
        ++tally_.skipped_room_change;
        return;
    }
    // The gate the ROM itself applies: `and A,$07` on (x | y). See the header.
    if (((a.x | a.y) & 0x07) != 0) {
        ++tally_.skipped_unaligned;
        return;
    }

    const int dx = static_cast<int>(b.x) - static_cast<int>(a.x);
    const int dy = static_cast<int>(b.y) - static_cast<int>(a.y);
    if (dx == 0 && dy == 0) {
        ++tally_.skipped_still;
        return;
    }
    if (dx != 0 && dy != 0) {
        // Each of the four call sites adjusts ONE axis ($0719 inc D, $074e inc E, $0786 dec E,
        // $07bd dec D). A frame that moved on both is either two calls or a warp, and guessing
        // which would be inventing the very thing under test.
        ++tally_.skipped_diagonal;
        return;
    }

    // getObjectPositionAndCollisionInfo (bank00:$0678).
    std::uint8_t d = static_cast<std::uint8_t>((a.y >> 3) - 2);
    std::uint8_t e = static_cast<std::uint8_t>((a.x >> 3) - 1);
    // The direction-specific adjustment at the call site, chosen by the axis that actually moved.
    if (dy > 0) d = static_cast<std::uint8_t>(d + 1);        // .south $0719
    else if (dy < 0) d = static_cast<std::uint8_t>(d - 1);   // .north $07bd
    else if (dx > 0) e = static_cast<std::uint8_t>(e + 1);   // .east  $074e
    else e = static_cast<std::uint8_t>(e - 1);               // .west  $0786
    // checkObjectTileCollisions ($18c0).
    d = static_cast<std::uint8_t>(d + 1);

    const auto mts = rom_->metatiles(s.room.map);
    if (mts.empty()) {
        ++tally_.skipped_unsettled;
        return;
    }
    // Two horizontally adjacent metatiles, ANDed ($18c7-$18d4).
    const std::uint16_t attr =
        static_cast<std::uint16_t>(attr_at(s.room, mts, d, e) &
                                   attr_at(s.room, mts, d, static_cast<std::uint8_t>(e + 1)));

    const world::LandClass cls = world::land_class(attr);
    switch (cls) {
        case world::LandClass::kOpen: ++tally_.cls_open; break;
        case world::LandClass::kHalfParity: ++tally_.cls_half_parity; break;
        case world::LandClass::kDoorDependent: ++tally_.cls_door; break;
    }

    ++tally_.tested;
    switch (world::tile_collision(a.collision, attr, d, e)) {
        case world::Passability::kPassable:
            ++tally_.agreed;
            break;
        case world::Passability::kDoorDependent:
            ++tally_.door_dependent;
            // Which maps these land on decides how much of the door path has to be reimplemented:
            // getDoorStatus returns immediately with B=0 when wMapEncodingType is 0 (the five RLE
            // maps $00 $01 $07 $0e $0f), and only does real work on the eleven template maps.
            lucent::debug("probe",
                          "door-dependent pass: map ${:02x} room ({},{}) at ({},{}) D={} E={} "
                          "attr=${:04x} doors=${:02x} enc={}",
                          s.room.map, s.room.x, s.room.y, a.x, a.y, d, e, attr, s.room.door_states, s.room.encoding_type);
            break;
        case world::Passability::kBlocked:
            ++tally_.disagreed;
            lucent::warn("probe",
                         "DISAGREE map ${:02x} room ({},{}) player ({},{}) -> ({},{})  "
                         "D={} E={} attr=${:04x} [{}] mode={}: the rule says BLOCKED and the game "
                         "moved anyway",
                         s.room.map, s.room.x, s.room.y, a.x, a.y, b.x, b.y, d, e, attr,
                         class_name(cls), a.collision & world::kModeMask);
            break;
    }
}

bool CollisionCheck::report() const {
    const auto& t = tally_;
    lucent::info("probe",
                 "collision check: {} frame(s) offered, {} move(s) tested — {} agreed, {} DISAGREED,"
                 " {} unanswerable (door path unread)",
                 t.frames, t.tested, t.agreed, t.disagreed, t.door_dependent);
    lucent::info("probe",
                 "  not evidence: {} unsettled, {} room change, {} not 8px-aligned (the game did "
                 "not run the check either), {} did not move, {} diagonal",
                 t.skipped_unsettled, t.skipped_room_change, t.skipped_unaligned, t.skipped_still,
                 t.skipped_diagonal);
    lucent::info("probe", "  branch reached: {} open, {} half-tile, {} door-dependent",
                 t.cls_open, t.cls_half_parity, t.cls_door);

    if (t.tested == 0) {
        lucent::error("probe",
                      "0 moves tested — this run PROVES NOTHING about the collision rule. A pass "
                      "here would be vacuous, so it is a failure.");
        return false;
    }
    // The whole point of the second stage is the half-tile branch. A run that only ever walked
    // through $30 cells has tested the rule the port ALREADY had, and saying otherwise would be
    // the exact overstatement this rewrite exists to undo.
    if (t.cls_half_parity == 0) {
        lucent::warn("probe",
                     "  0 of {} tested moves touched a half-tile cell, so the SECOND STAGE "
                     "(bank00:$1a0b) is untested by this run — it verifies the first stage only. "
                     "Walk somewhere with $10/$20 terrain to exercise it.",
                     t.tested);
    }
    if (t.disagreed > 0) {
        lucent::error("probe",
                      "{} move(s) the rule forbids and the game made anyway — the transcription in "
                      "src/world/collision.cpp is WRONG, or the coordinate chain is",
                      t.disagreed);
        return false;
    }
    return true;
}

}  // namespace ffa::probe
