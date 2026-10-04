#include "probe/collision_check.h"

#include "probe/room_attr.h"

#include "gb/symbols.h"
#include "lucent/log.h"

#include <algorithm>
#include <format>
#include <string>
#include <utility>

#include <cstdlib>
#include <span>

namespace ffa::probe {

enum class Heading : std::uint8_t { kEast, kWest, kNorth, kSouth };

namespace {

const char* class_name(world::LandClass c) {
    switch (c) {
    case world::LandClass::kOpen: return "open ($30)";
    case world::LandClass::kHalfParity: return "half-tile ($10/$20)";
    case world::LandClass::kDoorDependent: return "door-dependent ($00)";
    }
    return "?";
}

} // namespace

bool CollisionCheck::bind(const world::RomData* rom) {
    if (rom == nullptr || !rom->loaded()) {
        lucent::error("probe", "collision check needs the ROM's metatile attributes and did not get them — "
                               "CHECKING NOTHING");
        return false;
    }
    rom_ = rom;
    return true;
}

bool CollisionCheck::install_oracle(gb::Machine& machine, const gb::SymbolTable& syms, std::string& error) {
    const auto entry = syms.address_of("checkTileCollision");
    const auto objid = syms.address_of("wObjectIDCopy");
    if (!entry || !objid) {
        // An oracle bound to nothing records zero calls and then agrees with everything, which is
        // the single most misleading result this check could produce.
        error = "collision oracle needs checkTileCollision and wObjectIDCopy in rom.sym; "
                "refusing rather than recording nothing and calling it agreement";
        return false;
    }
    const std::uint16_t addr    = *entry;
    const std::uint16_t id_addr = *objid;
    tally_.oracle_on            = true;
    // The verdict sites: each of the four movement call sites does `call Z,
    // checkObjectTileCollisions` and then immediately branches on Z, so the flag at these
    // addresses IS the game's answer for the call that just returned.
    // EVERY site that consumes the verdict, and there are SIX, not four.
    //
    // The first four are bank 00's player-style movement dispatch: each is the instruction after a
    // `call Z, checkObjectTileCollisions` at $071d/$0752/$078a/$07c1. The other two are the NPC
    // path in BANK 03 — $449d and $550c also call checkObjectTileCollisions, and their verdicts
    // land at $44a0 (`pop DE / pop BC / pop HL / ret Z`; the pops preserve flags, so Z there is
    // still the collision answer) and $550f (`jr Z`). Watching only the first four is why 152
    // mode-0 calls a run were seen and never verified: mode-0 objects come through bank 03 and
    // their answer was consumed somewhere the oracle was not looking.
    //
    // BANK-QUALIFIED, because $44a0 and $550f are in the switchable region and every other bank has
    // an instruction at those addresses. An unqualified match here would pair a collision call with
    // whatever unrelated code happened to execute there — the same trap --trace hit when tracing
    // $4009 returned hits from banks $14 and $0f.
    struct Verdict {
        std::uint16_t pc;
        int bank;
    }; // bank < 0 => bank 00 / always-mapped
    static constexpr Verdict kVerdicts[] = {
        {0x0720, -1},
        {0x0755, -1},
        {0x078d, -1},
        {0x07c4, -1},
        {0x44a0, 0x03},
        {0x550f, 0x03},
        // AND THE PROJECTILE PATH, which is a DIFFERENT ROUTINE and was the whole mystery.
        // checkObjectTileCollisions ($18c0) calls the rule ONCE, at $18d9, and returns. The other
        // two call sites, $18f0 and $1902, belong to checkProjectileTileCollisions ($18dd) —
        // "used for enemy projectiles, player attacks, and spells" per the disassembly's own
        // header. Its verdicts land at $18f3 (`ld A,$00` does not touch flags) and $1905 (`pop BC
        // / pop DE / ld A,B` all preserve them). So the 152 calls a run that were "mode 0, seen
        // but never verified" are not an unnamed MOVEMENT MODE at all: they are projectile tests,
        // and they reach mode 0 legitimately because the $18f6 branch — taken when
        // (flags & $f0) == $40 — skips the `and A,$07 / jr Z, noCollision` guard that the other
        // path applies at $18e6.
        {0x18f3, -1},
        {0x1905, -1}};

    machine.on_execute([this, &machine, addr, id_addr](std::uint16_t pc, std::uint8_t) {
        // ── THE ORIGIN (issue #27) ──────────────────────────────────────────────────────────────
        // getObjectPositionAndCollisionInfo, bank00:$0678. Entered with HL = the object's base, and
        // the disassembly names the two bytes it reads: +04 is Y, +05 is X ($067c-$067e). It
        // returns at $0694 with D = (y>>3)-2 and E = (x>>3)-1, which src/world/collision.cpp's
        // tile_origin() transcribes. Comparing the two HERE, on one call, is the only check in this
        // file that can see the origin: everything else hands the rule a D and an E and the rule
        // never learns where they came from.
        if (pc == 0x0678) {
            const auto r = machine.registers();
            origin_base_ = r.hl;
            origin_y_    = machine.peek(static_cast<std::uint16_t>(r.hl + 4));
            origin_x_    = machine.peek(static_cast<std::uint16_t>(r.hl + 5));
            have_origin_ = true;
            return false;
        }
        if (pc == 0x0694) {
            // The `ret` has not executed yet, so D and E already hold what it leaves behind.
            if (!have_origin_) return false;
            have_origin_ = false;
            ++tally_.origin_calls;
            const auto want = world::tile_origin(origin_x_, origin_y_);
            const auto r    = machine.registers();
            const auto got =
                world::TileOrigin{static_cast<std::uint8_t>(r.de >> 8), static_cast<std::uint8_t>(r.de & 0xFF)};
            if (got.d == want.d && got.e == want.e) {
                ++tally_.origin_agreed;
            } else {
                ++tally_.origin_disagreed;
                if (tally_.origin_disagreed <= 8) {
                    lucent::warn("probe",
                                 "ORIGIN DISAGREE: object at ${:04x} pixel ({},{}) — the game "
                                 "computed D={} E={}, src/world/collision.cpp says D={} E={}",
                                 origin_base_, origin_x_, origin_y_, got.d, got.e, want.d, want.e);
                }
            }
            return false;
        }
        if (pc == 0x18C0) {
            // Entry to checkObjectTileCollisions, before its own pushes: [SP] is the caller.
            const auto r            = machine.registers();
            const std::uint16_t ret = static_cast<std::uint16_t>(
                machine.peek(r.sp) | (machine.peek(static_cast<std::uint16_t>(r.sp + 1)) << 8));
            const int m = machine.peek(id_addr) == game::kPlayerSlot ? -1 : 0;
            (void)m;
            // Below $4000 is always bank 00 whatever is currently mapped; labelling those with
            // the live bank printed "01:$0720" and "03:$0720" for the same bank-00 site.
            const std::uint32_t bank = ret < 0x4000 ? 0u : machine.rom_bank();
            ++tally_.caller_by_mode[(bank << 16) | ret];
            return false;
        }
        if (pc == addr) {
            // Tally EVERY object's mode before the player filter — see CollisionTally.
            const auto ra = machine.registers();
            const int m   = (ra.af >> 8) & world::kModeMask;
            ++tally_.mode_calls[m];
            if (machine.peek(id_addr) == game::kPlayerSlot) ++tally_.mode_calls_player[m];
            // Only the player's own call. wObjectIDCopy is written at bank00:$069b, before the
            // movement dispatch, so it names the object whose move is being tested.
            pending_obj_       = machine.peek(id_addr);
            pending_is_player_ = pending_obj_ == game::kPlayerSlot;
            const auto r       = machine.registers();
            // Everything the rule needs is in the guest's registers right here: A is the object's
            // collision byte, HL the ANDed attribute word, D and E the final tile coordinates. So
            // the rule can be evaluated on the game's OWN inputs — no position delta, no frame
            // selection, no reconstruction to be wrong about.
            pending_      = Pending{static_cast<std::uint8_t>(r.af >> 8), r.hl, static_cast<std::uint8_t>(r.de >> 8),
                                    static_cast<std::uint8_t>(r.de & 0xFF), static_cast<std::uint8_t>(r.bc & 0xFF)};
            have_pending_ = true;
            oracle_de_.emplace_back(pending_.d, pending_.e);
            return false;
        }
        for (const auto& vd : kVerdicts) {
            if (pc != vd.pc) continue;
            if (vd.bank >= 0 && machine.rom_bank() != vd.bank) continue;
            const std::uint16_t v = vd.pc;
            // checkObjectTileCollisions can return via noCollision ($1909) without ever reaching
            // checkTileCollision, so a verdict with nothing pending is not this rule's business.
            if (!have_pending_) return false;
            have_pending_   = false;
            const bool z    = (machine.registers().af & 0x80) != 0; // Z = collision, per the ROM
            const auto want = z ? world::Passability::kBlocked : world::Passability::kPassable;
            world::DoorContext door;
            door.encoding      = prev_.room.encoding_type;
            door.dir_flags     = pending_.c;
            door.metatile_attr = [this](int dd, int ee) {
                return metatile_attr(static_cast<std::uint8_t>(dd), static_cast<std::uint8_t>(ee));
            };
            // The door-location table lives at $2221, in bank 0, which is always mapped — so read
            // it out of the RUNNING machine rather than from a separate copy of the ROM. Same bytes
            // the game itself is comparing against, by construction.
            door.rom_byte      = [&machine](std::uint16_t a) { return machine.peek(a); };
            const bool is_door = (pending_.mode & world::kModeMask) == 1 && (pending_.attr & 0x0030) == 0;
            const auto got     = world::tile_collision(pending_.mode, pending_.attr, pending_.d, pending_.e,
                                                       have_prev_ ? &door : nullptr);
            // ALL objects, bucketed by mode — but ONLY when the verdict belongs to the same object
            // as the call. checkTileCollision and the four verdict sites are separate hooks, so
            // "the next verdict after this call" is an ASSUMPTION, and it is the assumption that
            // would manufacture disagreements out of thin air.
            if (machine.peek(id_addr) != pending_obj_) {
                ++tally_.any_obj_mismatch;
            } else {
                const int m = pending_.mode & world::kModeMask;
                ++tally_.any_calls[m];
                if (got == world::Passability::kDoorDependent) ++tally_.any_unanswerable[m];
                else if (got == want) ++tally_.any_agreed[m];
                else {
                    ++tally_.any_disagreed[m];
                    lucent::warn("probe",
                                 "EXACT DISAGREE (mode {}, non-player object allowed) @${:04x}: "
                                 "attr=${:04x} D={} E={} — the game said {}, the rule says {}",
                                 m, v, pending_.attr, pending_.d, pending_.e, z ? "BLOCKED" : "passable",
                                 got == world::Passability::kBlocked ? "BLOCKED" : "passable");
                }
            }
            // Everything below this line stays PLAYER-ONLY, so the figures existing claims quote
            // keep meaning exactly what they meant.
            if (!pending_is_player_) return false;
            ++tally_.exact_calls;
            if (is_door) {
                if (got != world::Passability::kDoorDependent) {
                    // $19f1: bits 0 and 1 of C are east and west.
                    if (pending_.c & 0x03) ++tally_.door_horizontal;
                    else ++tally_.door_vertical;
                    if (pending_.c & 0x80) ++tally_.door_c_bit7;
                }
                // What the explorer's heuristic would have said about this same call.
                const world::Passability plain =
                    world::tile_collision(pending_.mode, pending_.attr, pending_.d, pending_.e);
                bool heur = plain != world::Passability::kBlocked;
                if (plain == world::Passability::kDoorDependent) {
                    const int hd = pending_.d, he = pending_.e;
                    const bool lr = (he <= 1 || he >= 18), tb = (hd <= 1 || hd >= 14);
                    heur = (lr && !tb && hd >= 6 && hd <= 9) || (tb && !lr && he >= 8 && he <= 11);
                }
                if ((heur ? world::Passability::kPassable : world::Passability::kBlocked) == want) {
                    ++tally_.heur_agreed;
                } else {
                    ++tally_.heur_disagreed;
                    const int hd = pending_.d, he = pending_.e;
                    if (hd <= 1 || hd >= 14 || he <= 1 || he >= 18) ++tally_.heur_wrong_ring;
                    else ++tally_.heur_wrong_interior;
                    if (heur) ++tally_.heur_false_open;
                    else ++tally_.heur_false_shut;
                    lucent::debug("probe",
                                  "heuristic wrong @${:04x}: D={} E={} C=${:02x} attr=${:04x} — "
                                  "game said {}, heuristic said {}",
                                  v, hd, he, pending_.c, pending_.attr, z ? "BLOCKED" : "passable",
                                  heur ? "passable" : "BLOCKED");
                }

                if (got == world::Passability::kDoorDependent) ++tally_.door_declined;
                else if (got == want) {
                    ++tally_.door_answered;
                    ++tally_.door_agreed;
                } else {
                    ++tally_.door_answered;
                    ++tally_.door_disagreed;
                }
            }
            if (got == world::Passability::kDoorDependent) {
                ++tally_.exact_unanswerable;
            } else if (got == want) {
                ++tally_.exact_agreed;
            } else {
                ++tally_.exact_disagreed;
                lucent::warn("probe",
                             "EXACT DISAGREE @${:04x}: mode={} attr=${:04x} D={} E={} — the game "
                             "said {}, the rule says {}",
                             v, pending_.mode & world::kModeMask, pending_.attr, pending_.d, pending_.e,
                             z ? "BLOCKED" : "passable", got == world::Passability::kBlocked ? "BLOCKED" : "passable");
            }
            const auto cls = world::land_class(pending_.attr);
            if ((pending_.mode & world::kModeMask) == 1) {
                if (cls == world::LandClass::kHalfParity) {
                    ++tally_.exact_half_parity;
                    // Same discriminator the rule uses at $1a14: $20 clear means the $1a28 form.
                    if ((pending_.attr & 0x0020) == 0) ++tally_.exact_parity_1a28;
                    else ++tally_.exact_parity_1a20;
                } else if (cls == world::LandClass::kOpen) ++tally_.exact_open;
                else ++tally_.exact_door;
            }
            return false;
        }
        return false;
    });
    return true;
}

std::uint16_t CollisionCheck::metatile_attr(std::uint8_t d, std::uint8_t e) const {
    // The door path and the delta path must resolve a metatile IDENTICALLY, or a disagreement
    // between them would be this file's bug rather than the rule's. One attr_at, one clamp.
    if (!rom_) return 0;
    return room_attr(prev_.room, rom_->metatiles(prev_.room.map), d, e);
}

void CollisionCheck::observe(const game::Snapshot& s) {
    ++tally_.frames;
    // Drained EVERY frame, including ones this probe skips. A call the game made on a frame the
    // probe declined to predict is still a fact about the coordinate model, and letting those
    // accumulate silently would flatter the match rate.
    // A capture whose verdict site is never reached must NOT pair with the next frame's verdict:
    // that would invent a disagreement out of two unrelated events. Staleness is bounded to one
    // frame here, and the drop is counted so it cannot hide.
    if (have_pending_) {
        ++tally_.exact_abandoned;
        have_pending_ = false;
    }
    // Same rule for the origin: an entry at $0678 with no $0694 behind it by the next frame was not
    // a completed call, and pairing it with the next one would invent a disagreement.
    if (have_origin_) {
        ++tally_.origin_abandoned;
        have_origin_ = false;
    }
    std::vector<std::pair<std::uint8_t, std::uint8_t>> calls;
    calls.swap(oracle_de_);
    tally_.oracle_calls += static_cast<int>(calls.size());
    struct Drain {
        CollisionTally* t;
        const std::vector<std::pair<std::uint8_t, std::uint8_t>>* c;
        bool counted = false;
        ~Drain() {
            if (!counted) t->oracle_unpredicted += static_cast<int>(c->size());
        }
    } drain{&tally_, &calls};
    const game::Snapshot prev = prev_;
    const bool had_prev       = have_prev_;
    prev_                     = s;
    have_prev_                = true;
    if (!had_prev) return;

    const auto& a = prev.player_entity();
    const auto& b = s.player_entity();
    if (!a.onscreen() || !b.onscreen() || prev.room.scroll_direction != 0 || s.room.scroll_direction != 0) {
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

    // THE HEADING COMES FROM THE GUEST'S OWN BYTE, NOT FROM THE POSITION DELTA. This probe used to
    // infer it from dx/dy, which is wrong and made it test cells the game never evaluated: the
    // movement byte carries SEVERAL direction bits at once (0, 2, 6, 8, 10, 12, 14 and 129/132/136
    // observed at $1991 — 12 is north AND south) and the dispatcher at bank00:$06fc picks exactly
    // one by priority. Transcribed in its own order, including the fall-through: `bit 0,C -> .east
    // / bit 1,C -> .west / bit 2,C -> .north / else .south`, so a byte with NO direction bits set
    // still means south.
    const std::uint8_t dir = a.facing();
    const Heading heading  = (dir & 0x01)   ? Heading::kEast
                             : (dir & 0x02) ? Heading::kWest
                             : (dir & 0x04) ? Heading::kNorth
                                            : Heading::kSouth;

    // The dispatcher's heading and the axis the sprite actually moved on should agree. When they
    // do not, the frame is not evidence about the tile rule — something other than this call moved
    // the object (a script, knockback, a second call) — and counting it either way would be an
    // invented result. It is counted separately instead, because a large number here would mean
    // the heading model is still wrong and the whole gate should be doubted again.
    const bool consistent =
        (heading == Heading::kEast && dx > 0 && dy == 0) || (heading == Heading::kWest && dx < 0 && dy == 0) ||
        (heading == Heading::kNorth && dy < 0 && dx == 0) || (heading == Heading::kSouth && dy > 0 && dx == 0);
    if (!consistent) {
        ++tally_.skipped_heading_mismatch;
        return;
    }

    // getObjectPositionAndCollisionInfo (bank00:$0678) — world::tile_origin is the one owner of
    // that conversion, and the ORIGIN block above is what proves it against the guest.
    std::uint8_t d = world::tile_origin(a.x, a.y).d;
    std::uint8_t e = world::tile_origin(a.x, a.y).e;
    // The adjustment made at the call site the dispatcher chose.
    switch (heading) {
    case Heading::kSouth: d = static_cast<std::uint8_t>(d + 1); break; // $0719 inc D
    case Heading::kNorth: d = static_cast<std::uint8_t>(d - 1); break; // $07bd dec D
    case Heading::kEast: e = static_cast<std::uint8_t>(e + 1); break;  // $074e inc E
    case Heading::kWest: e = static_cast<std::uint8_t>(e - 1); break;  // $0786 dec E
    }
    // checkObjectTileCollisions ($18c0).
    d = static_cast<std::uint8_t>(d + 1);

    const auto mts = rom_->metatiles(s.room.map);
    if (mts.empty()) {
        ++tally_.skipped_unsettled;
        return;
    }
    // Two horizontally adjacent metatiles, ANDed ($18c7-$18d4).
    const std::uint16_t attr = static_cast<std::uint16_t>(room_attr(s.room, mts, d, e) &
                                                          room_attr(s.room, mts, d, static_cast<std::uint8_t>(e + 1)));

    const world::LandClass cls = world::land_class(attr);
    switch (cls) {
    case world::LandClass::kOpen: ++tally_.cls_open; break;
    case world::LandClass::kHalfParity: ++tally_.cls_half_parity; break;
    case world::LandClass::kDoorDependent: ++tally_.cls_door; break;
    }

    // Every coordinate this probe claims the game evaluated, dumpable so it can be CHECKED
    // against a guest trace of $190f rather than trusted.
    lucent::debug("probe", "tested D={} E={} mode={}", d, e, a.collision & world::kModeMask);
    ++tally_.tested;

    if (tally_.oracle_on) {
        drain.counted = true;
        if (calls.empty()) {
            ++tally_.predicted_no_call;
            lucent::debug("probe", "predicted D={} E={} but the game made no player call", d, e);
        } else {
            // The game can make several calls in one frame (the dispatcher may run more than one
            // object step). A match against ANY of them is the weakest honest test; a mismatch
            // against ALL of them is unambiguous.
            const bool hit =
                std::any_of(calls.begin(), calls.end(), [&](const auto& p) { return p.first == d && p.second == e; });
            if (hit) {
                ++tally_.oracle_matched;
            } else {
                ++tally_.oracle_mispredicted;
                lucent::debug("probe", "MISPREDICT map ${:02x} predicted D={} E={}, game used {}", s.room.map, d, e,
                              [&] {
                                  std::string out;
                                  for (const auto& p : calls) out += std::format("({},{}) ", p.first, p.second);
                                  return out;
                              }());
            }
            // Any extra calls beyond the one matched are unpredicted.
            tally_.oracle_unpredicted += static_cast<int>(calls.size()) - (hit ? 1 : 0);
        }
    }
    switch (world::tile_collision(a.collision, attr, d, e)) {
    case world::Passability::kPassable: ++tally_.agreed; break;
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
                     s.room.map, s.room.x, s.room.y, a.x, a.y, b.x, b.y, d, e, attr, class_name(cls),
                     a.collision & world::kModeMask);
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
                 "not run the check either), {} did not move, {} moved on an axis the dispatcher did not choose",
                 t.skipped_unsettled, t.skipped_room_change, t.skipped_unaligned, t.skipped_still,
                 t.skipped_heading_mismatch);
    lucent::info("probe", "  branch reached: {} open, {} half-tile, {} door-dependent", t.cls_open, t.cls_half_parity,
                 t.cls_door);

    if (t.oracle_on) {
        // THE ORIGIN FIRST, because everything below it is downstream of it and cannot see it.
        // Every other number in this report is the RULE evaluated on a D and an E; none of them
        // says where the D and the E came from. This one does, and it is the check issue #27 says a
        // fit could not be replaced by.
        lucent::info("probe",
                     "  ORIGIN (getObjectPositionAndCollisionInfo, bank00:$0678, on the guest's own "
                     "object bytes): {} call(s), {} agreed, {} DISAGREED with "
                     "world::tile_origin(x, y) = ((y>>3)-2, (x>>3)-1).",
                     t.origin_calls, t.origin_agreed, t.origin_disagreed);
        if (t.origin_calls == 0) {
            lucent::warn("probe", "    0 origin call(s): this replay never reached $0678, so the coordinate "
                                  "ORIGIN is unchecked here and every number below it says nothing about it");
        }
        if (t.origin_abandoned > 0) {
            lucent::warn("probe",
                         "    {} origin call(s) entered and never returned within their "
                         "frame — not compared",
                         t.origin_abandoned);
        }
        // The authoritative verdict first, because everything below it is the weaker check.
        lucent::info("probe",
                     "  EXACT (the guest's own inputs and the guest's own answer): {} player "
                     "call(s) to checkTileCollision — {} agreed, {} DISAGREED, {} unanswerable "
                     "(door path unread). Land branches reached: {} open, {} half-tile, {} door.",
                     t.exact_calls, t.exact_agreed, t.exact_disagreed, t.exact_unanswerable, t.exact_open,
                     t.exact_half_parity, t.exact_door);
        if (t.exact_half_parity > 0) {
            lucent::info("probe",
                         "    of those half-tile call(s): {} took $1a28 ((D & E) odd, attr $10 alone) "
                         "and {} took $1a20 (((D+1) & E) odd, attr $20 alone). A ZERO on either side "
                         "means that sub-branch is still covered by unit tests only, however large the "
                         "total is.",
                         t.exact_parity_1a28, t.exact_parity_1a20);
        }
        // The door path gets its own line, with the declined count beside the answered one. A
        // "0 disagreements" that came from answering nothing is the failure mode this reports its
        // way out of.
        const int door_total = t.door_answered + t.door_declined;
        if (door_total > 0) {
            lucent::info("probe",
                         "  DOOR PATH ($1991-$1a0a): {} land call(s) with (attr & $30) == 0 — {} "
                         "answered ({} agreed, {} DISAGREED), {} declined. Every branch is transcribed now, so "
                         "a NON-ZERO declined count means a path nobody has seen yet",
                         door_total, t.door_answered, t.door_agreed, t.door_disagreed, t.door_declined);
            lucent::info("probe",
                         "    of the {} answered: {} took the horizontal test ($19bc), {} the "
                         "vertical one ($19f1). A run where one of these is 0 has verified ONE "
                         "sub-branch, not the door path.",
                         t.door_answered, t.door_horizontal, t.door_vertical);
            lucent::info("probe",
                         "    {} of those {} arrived with bit 7 of C set, which $19bc XORs into "
                         "its verdict. Reported because it is the one input to the branch that is "
                         "not the direction; a run where it is never set says the branch was only "
                         "exercised one way, not that bit 7 does not matter.",
                         t.door_c_bit7, t.door_answered);
            lucent::info("probe",
                         "    THE PLANNER'S HEURISTIC on these same {} door call(s): {} agreed, {} "
                         "DISAGREED. The explorer uses this because the door path needs the guest's "
                         "C register; this is what that costs in accuracy (issue #38).",
                         door_total, t.heur_agreed, t.heur_disagreed);
            if (t.heur_disagreed > 0) {
                lucent::info("probe",
                             "      of those {} wrong: {} on the boundary ring, {} in the interior; "
                             "{} were falsely OPEN and {} falsely SHUT. The heuristic is a claim "
                             "about the ring, so interior errors mean its shape is wrong, not just "
                             "its extent — and false-open is the error a planner pays for.",
                             t.heur_disagreed, t.heur_wrong_ring, t.heur_wrong_interior, t.heur_false_open,
                             t.heur_false_shut);
            }
        }
        {
            std::string all, mine;
            long total = 0;
            for (int m = 0; m < 8; ++m) {
                total += t.mode_calls[m];
                if (t.mode_calls[m]) all += std::format("{}:{} ", m, t.mode_calls[m]);
                if (t.mode_calls_player[m]) mine += std::format("{}:{} ", m, t.mode_calls_player[m]);
            }
            lucent::info("probe", "  MOVEMENT MODES over all {} call(s) by any object — {}| player only: {}", total,
                         all.empty() ? "(none) " : all, mine.empty() ? "(none)" : mine);
            {
                // PER MODE, ACROSS EVERY OBJECT — the modes the player never uses are exactly the ones the
                // rule was transcribed blind, so this is the report that can retire that gap or confirm it.
                lucent::Line ln;
                ln.add("  PER-MODE against the guest's own answer, ALL objects:");
                // SEEN vs VERIFIED, per mode, because they are wildly different and only the first is
                // obvious. Mode 0 is CALLED 152 times on the fixtures and verified ZERO times: its answer
                // never comes back through the four verdict sites this oracle watches, so those calls are
                // evidence that the mode exists, not evidence that the rule is right about it. Reporting
                // only the verified count printed "mode 0 NOT reached", which is false and reads as
                // "there is nothing to check here".
                int named = 0, seen_unverified = 0, unseen = 0;
                for (int m = 0; m < 8; ++m) {
                    const int seen = t.mode_calls[m];
                    if (seen == 0 && t.any_calls[m] == 0) {
                        ++unseen;
                        continue;
                    }
                    if (t.any_calls[m] == 0) {
                        ++seen_unverified;
                        ln.add(" mode {}: {} call(s) seen but 0 VERIFIED (no verdict of its own);", m, seen);
                        continue;
                    }
                    ++named;
                    ln.add(" mode {}: {}/{} verified of {} seen", m, t.any_agreed[m], t.any_calls[m], seen);
                    if (t.any_disagreed[m]) ln.add(" **{} DISAGREED**", t.any_disagreed[m]);
                    if (t.any_unanswerable[m]) ln.add(" ({} unanswerable)", t.any_unanswerable[m]);
                    ln.add(";");
                }
                ln.add("  {} mode(s) verified, {} CALLED BUT NEVER VERIFIED, {} not reached at all. Only "
                       "the first group has evidence; a mode in either of the others is transcribed "
                       "against none, whatever the call totals say.",
                       named, seen_unverified, unseen);
                {
                    lucent::Line cl;
                    cl.add("  CALLERS of checkObjectTileCollisions seen this run (bank:return-addr x n):");
                    for (const auto& [k, n] : t.caller_by_mode) cl.add(" {:02x}:${:04x} x{}", k >> 16, k & 0xffff, n);
                    cl.add("  — a return address NOT in {{00:$0720 $0755 $078d $07c4, 03:$44a0 $550f}} is a "
                           "verdict site the oracle does not watch, and every call through it is counted "
                           "as seen and never verified.");
                    cl.flush(lucent::Level::Info, "probe");
                }
                ln.add("  {} capture(s) DROPPED because the verdict site belonged to a different object "
                       "than the call; those are pairing failures, not rule failures, and are scored as "
                       "neither.",
                       t.any_obj_mismatch);
                ln.flush(lucent::Level::Info, "probe");
            }
            lucent::warn("probe", "  a mode absent from that list is transcribed against NO evidence: mode 1 "
                                  "is land, 5 is water, and 0/2/3/4/6/7 are not even named");
        }
        if (t.exact_abandoned > 0) {
            lucent::warn("probe",
                         "  {} capture(s) never reached a verdict site and were dropped rather "
                         "than paired with a later call — if this is large the pairing is wrong",
                         t.exact_abandoned);
        }
        if (t.exact_calls == 0) {
            lucent::warn("probe", "  0 exact call(s): this replay never made the player test a tile, so it "
                                  "is not evidence about the rule in either direction");
        }
        if (t.exact_half_parity == 0 && t.exact_calls > 0) {
            lucent::warn("probe",
                         "  0 of {} exact call(s) hit a half-tile cell, so the SECOND STAGE "
                         "(bank00:$1a0b) is still checked by unit tests only",
                         t.exact_calls);
        }
        const int denom = t.oracle_calls;
        lucent::info("probe",
                     "  PER-EVENT vs the guest: the game made {} player call(s) to "
                     "checkTileCollision; this probe predicted the same (D,E) on {}, a DIFFERENT "
                     "one on {}, and predicted nothing for {}. It also predicted {} test(s) the "
                     "game never made.",
                     denom, t.oracle_matched, t.oracle_mispredicted, t.oracle_unpredicted, t.predicted_no_call);
        if (denom == 0 && t.tested > 0) {
            lucent::error("probe",
                          "  CONTRADICTION: this probe claims it tested {} move(s), and the game "
                          "made ZERO player calls to checkTileCollision in the same run. Those "
                          "moves were not collision events at all — the player was moved by "
                          "something else. Every one of those {} 'agreements' is vacuous.",
                          t.tested, t.tested);
        } else if (denom == 0) {
            lucent::warn("probe", "  the replay never made a player collision call; nothing here "
                                  "is evidence either way");
        } else {
            lucent::info("probe",
                         "  coordinate model agrees on {}/{} ({:.1f}%) of the game's own "
                         "player calls",
                         t.oracle_matched, denom, 100.0 * t.oracle_matched / denom);
        }
    } else {
        lucent::warn("probe", "  per-event oracle NOT installed, so nothing here checks that the (D,E) this "
                              "probe computes is the (D,E) the game used");
    }

    // THE DELTA PATH NO LONGER DECIDES ANYTHING. Its frame selection is unsound — it counted nine
    // "agreements" on a fixture where the game made no player call at all — so its agreements are
    // not evidence and its disagreements are only a hint. The exact check above asks the same
    // question of the guest instead of reconstructing it, and that is what the gate turns on.
    if (t.disagreed > 0) {
        lucent::warn("probe",
                     "  {} disagreement(s) from the untrusted DELTA path — a hint about where to "
                     "look, not a result",
                     t.disagreed);
    }
    if (t.oracle_on && t.origin_disagreed > 0) {
        lucent::error("probe",
                      "{} call(s) where world::tile_origin disagreed with the D and E the game "
                      "itself computed at bank00:$0694. This is not a reconstruction error — the "
                      "ORIGIN in src/world/collision.cpp is wrong, and every D and E derived from "
                      "it names a cell the game never evaluated.",
                      t.origin_disagreed);
        return false;
    }
    if (t.oracle_on && t.exact_disagreed > 0) {
        lucent::error("probe",
                      "{} call(s) where the rule disagreed with the game on the game's OWN inputs. "
                      "This is not a reconstruction error — src/world/collision.cpp is wrong.",
                      t.exact_disagreed);
        return false;
    }
    return true;
}

} // namespace ffa::probe
