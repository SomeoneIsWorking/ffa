// Does src/world/collision.h agree with what the game actually did?
//
// world/collision.cpp is a TRANSCRIPTION: every branch has a ROM address beside it, and the unit
// tests prove the C++ says what the listing says. That is not the same as proving the listing is
// the rule the running game obeys, and the difference is exactly what separates `re-partial` from
// `re-verified` in third_party/FFA-Disassembly/docs/re-frontier.md. This closes it.
//
// ── DISTRUSTED: the direction inference below is unsound ───────────────────────────────────────
//
// This probe infers the movement direction from the position delta between two frames. A guest
// trace (ffa --trace, instrument I007) shows that is not what the game does: the object's movement
// byte carries SEVERAL direction bits at once — 0, 2, 6, 8, 10, 12, 14 and 129/132/136 all observed
// at bank00:$1991, and 12 is north AND south — and the dispatcher at 00:06fc picks ONE heading from
// them by priority E > W > N > S. That heading is not necessarily the axis the sprite visibly moved
// on, so the D/E computed below can name a cell the game never evaluated. The trace confirms it:
// the game never evaluates the (D=0, E=14) this probe attributed to the failing map $01 moves.
//
// FIXED, MEASURABLY BUT NOT COMPLETELY (2026-08-11). The heading now comes from the guest's own
// movement byte with the dispatcher's priority applied, and the improvement is measured rather
// than asserted: dumping every coordinate this probe claims the game evaluated and comparing it
// against a guest trace of $190f gives 124 of 141 distinct (D,E) pairs present in the set the game
// really evaluated. Before the fix, the coordinates behind the failing moves were absent entirely.
//
// SEVENTEEN ARE STILL OUTSIDE THAT SET, so this stays DISTRUSTED (instrument I006). Note also that
// set containment is necessary, not sufficient: the traced set includes every object, not just the
// player, so a probe coordinate can be "present" because an enemy happened to use it. A per-event
// comparison is the honest next check.
//
// A PASS FROM THIS IS THEREFORE STILL A CHANGE DETECTOR, NOT VERIFICATION. It does discriminate,
// which is why it is kept: the old one-stage rule fails it with 21 disagreements and exit 1 while
// the transcribed rule passes with 0. Reproduce the coordinate check with
// FFA_LUCENT_DEBUG=probe (the `tested D=.. E=..` lines) against `--trace '$190f'`.
//
// ── the test, and why it is one-directional on purpose ─────────────────────────────────────────
//
// If the player MOVED from one 8-pixel grid point into a neighbouring cell, the game evaluated the
// rule at that moment and let it through. So the rule must not say kBlocked. Every such move is a
// falsification opportunity, and the whole reason the earlier fitting attempt (issue #29) could
// not settle anything is that it had no term for the branches this now exercises.
//
// The converse — the player did NOT move, so the rule must say blocked — is NOT tested, and must
// not be, because it has confounders the probe cannot see: no input was given, the playfield
// boundary refused it (checkPlayfieldBoundaryCollision), another object was in the way
// (playerCollisionHandling), or the game was in a state that skips movement entirely. Counting
// those as disagreements would produce failures that say nothing about this rule. A one-directional
// test that can actually fire beats a two-directional one whose negative half is noise.
//
// ── the 8-pixel gate ───────────────────────────────────────────────────────────────────────────
//
// The tile check is not run every frame. At each of the four call sites the sequence is
// `call getObjectPositionAndCollisionInfo / inc D / and A,$07 / ld A,B / call Z, ...` — and the A
// being masked is that routine's return value, "x position ORed with y position". So the collision
// call is CONDITIONAL on (x|y) & 7 == 0: FFA tests terrain only when the object sits exactly on an
// 8-pixel grid point, and between grid points a move already in progress simply continues. Frames
// that are not aligned are therefore not evidence either way and are excluded — and counted, so
// the exclusion is visible rather than silent.
#pragma once

#include <cstdint>
#include <map>

#include <vector>

#include "game/state.h"
#include "gb/machine.h"
#include "world/collision.h"
#include "world/rom_data.h"

namespace ffa::gb {
class SymbolTable;
}

namespace ffa::probe {

struct CollisionTally {
    int frames              = 0; // every frame offered
    int skipped_unsettled   = 0; // mid-transition or the player is not on screen
    int skipped_room_change = 0; // the room changed between the two samples
    int skipped_unaligned   = 0; // (x|y) & 7 != 0: the game did not run the check either
    int skipped_still       = 0; // aligned but did not move: no evidence, see the header
    // The dispatcher's chosen heading did not match the axis the sprite moved on, so
    // something other than this call moved it. Not evidence either way — but a LARGE
    // number here means the heading model is wrong again and the gate should be doubted.
    int skipped_heading_mismatch = 0;

    int tested         = 0; // moves the rule was asked about
    int agreed         = 0; // rule said passable, the game moved
    int disagreed      = 0; // rule said BLOCKED and the game moved anyway — a falsification
    int door_dependent = 0; // rule declined to answer; getDoorStatus is unread

    // Which branch each tested move exercised. A run whose `half_parity` is 0 has not tested the
    // second stage at all, and must not be reported as having verified it.
    int cls_open = 0, cls_half_parity = 0, cls_door = 0;

    // The per-event oracle: what the GAME actually passed to checkTileCollision for the player,
    // on the same frame, compared against what this probe predicted. This is the check that
    // decides whether the coordinate chain is right; the earlier set-containment comparison could
    // be satisfied by an enemy happening to use the same cell.
    bool oracle_on          = false;
    int oracle_calls        = 0; // player calls the game made
    int oracle_matched      = 0; // ... where the probe predicted the same (D,E) that frame
    int oracle_mispredicted = 0; // ... where it predicted a DIFFERENT (D,E)
    int oracle_unpredicted  = 0; // ... where the probe predicted nothing at all
    int predicted_no_call   = 0; // the probe predicted a test the game never made

    // THE AUTHORITATIVE CHECK. Evaluated on the guest's OWN inputs at checkTileCollision — its A,
    // HL, D and E — against the guest's OWN answer, the Z flag the call site branches on. No
    // position delta, no reconstructed coordinate, no frame selection, so none of the things that
    // made the counters above untrustworthy can affect these.
    int exact_calls = 0, exact_agreed = 0, exact_disagreed = 0, exact_unanswerable = 0;
    // Of the calls the door path was asked about, how it went. `door_declined` is the encoding-1
    // maps, where getDoorStatus consults a table nobody has read — those are still unanswerable
    // and must not be counted as anything else.
    int door_answered = 0, door_agreed = 0, door_disagreed = 0, door_declined = 0;
    // WHICH door sub-branch each answered call took. 29 agreements that are all one branch verify
    // one branch, not the path — claim C028's own falsifier says to check this before leaning on
    // it, so the number is reported rather than left to be asked for.
    int door_horizontal = 0, door_vertical = 0;
    // Of the PLAYER's door calls, how many arrived with bit 7 of C set. $19bc's verdict is
    // (C>>7) XOR (D&1), so bit 7 is the one input to that branch which is not the direction.
    // Counted for the player ALONE and that distinction is the point: a --trace count sees every
    // object and gave 5-of-26 here, where the player's own share is 0-of-29. Claim C029 was built
    // on the --trace number and was falsified by this one.
    int door_c_bit7 = 0;
    // THE PLANNER'S RULE, scored on the same calls as the real one. The explorer cannot use the
    // door path and falls back to a doorway heuristic; this says what that heuristic would have
    // answered on calls the game actually made, so the two are compared on identical evidence
    // instead of on their effect on a wandering run (issue #38).
    int heur_agreed = 0, heur_disagreed = 0;
    // WHERE the heuristic is wrong, split the way it is BUILT: it is a statement about the
    // boundary ring, so if its errors were all in the interior the shape of the guess would be
    // fine and only its extent wrong. Split so that distinction is visible instead of assumed.
    int heur_wrong_ring = 0, heur_wrong_interior = 0;
    // Every call to checkTileCollision by ANY object, tallied by movement mode. The verified set
    // above is player-only and turns out to be entirely mode 1, so "0 disagreements" says nothing
    // about the other seven branches. This is the denominator for that: which modes the game
    // actually uses, and which are transcribed against no evidence at all.
    long mode_calls[8]        = {0, 0, 0, 0, 0, 0, 0, 0};
    long mode_calls_player[8] = {0, 0, 0, 0, 0, 0, 0, 0};
    int heur_false_open = 0, heur_false_shut = 0; // said passable / said blocked, wrongly
    int exact_open = 0, exact_half_parity = 0, exact_door = 0;
    // THE TWO PARITY SUB-BRANCHES, SPLIT. "149 half-tile calls" is an aggregate over $1a28
    // ((D & E) odd, attr $10 alone) and $1a20 (((D+1) & E) odd, attr $20 alone), and if only one
    // ever fired the other is still unit-tested only while the total implies otherwise — which is
    // exactly the overstatement claim C045's falsifier names. Counted apart so the report cannot
    // make that claim without the evidence.
    int exact_parity_1a28 = 0, exact_parity_1a20 = 0;
    // EVERY OBJECT'S CALL, PER MODE — kept apart from the player-only tally above so the numbers
    // existing claims cite do not silently change meaning.
    //
    // The exact oracle was filtered to the player, which was right for the DELTA-based model (it
    // needed the player's position) and is a pure loss for this one: the guest hands us A, HL, D
    // and E at the call and the Z flag at the verdict, and those are the object's own registers
    // whoever it belongs to. The cost was concrete — modes 0/2/4/6/7 are transcribed against NO
    // evidence (frontier step metatile-collision) while the game was making 152 mode-0 calls per
    // run from other objects and the probe was dropping every one on the floor.
    std::array<int, 8> any_calls{}, any_agreed{}, any_disagreed{}, any_unanswerable{};
    // Captures whose verdict site belonged to a DIFFERENT object than the call. If this is nonzero
    // the pairing is unsound for non-player objects and every per-mode figure above is suspect —
    // reported, never silently dropped, because 98 "disagreements" that are really mispairings
    // would read as a defect in the collision rule.
    int any_obj_mismatch = 0;
    // WHO CALLS checkObjectTileCollisions, by return address, for the modes that never reach a
    // verdict site. Mode 0 is called 152 times a run and verified zero times even with all six
    // known verdict sites watched, so it enters from a caller nobody has enumerated. Read off the
    // stack at $18c0's entry, before it pushes anything, so [SP] IS the caller's return address.
    std::map<std::uint32_t, int> caller_by_mode; // (mode << 16) | return address -> count
    int exact_abandoned = 0;                     // captured at $190f but no verdict site followed in that frame

    // ── THE ORIGIN, CHECKED ON THE GUEST'S OWN CALLS (issue #27) ─────────────────────────────────
    //
    // Everything above evaluates the RULE on the guest's own registers, which says nothing about
    // where D and E CAME FROM: hand the rule a fitted (+16,+0) origin and it still agrees on every
    // call, because the rule is a function of D and E and never sees a pixel. The origin is
    // therefore checked separately, at the one routine that computes it:
    //
    //   getObjectPositionAndCollisionInfo (bank00:$0678) — entered with HL = the object's base, so
    //   y is at [HL+4] and x at [HL+5]; returns at $0694 with D = (y>>3)-2 and E = (x>>3)-1.
    //
    // Captured at $0678, compared at $0694, on the same call: no position delta, no frame
    // selection, no reconstruction. A wrong origin cannot survive it, and the fitted offset of
    // issue #27 fails it on the first call.
    int origin_calls     = 0; // $0678 entries paired with a $0694 return
    int origin_agreed    = 0; // ... where D and E are the formula applied to the object's own bytes
    int origin_disagreed = 0; // ... and where they are not. The gate turns on this being zero.
    int origin_abandoned = 0; // entered and never seen to return
};

class CollisionCheck {
  public:
    // Needs the ROM for metatile attributes. Returns false if `rom` is not loaded — a checker
    // silently running with no attribute table would agree with everything.
    bool bind(const world::RomData* rom);

    // Installs an execution hook at checkTileCollision that records the (D,E) the GAME used for
    // the PLAYER's own call, identified by wObjectIDCopy. Read-only. Returns false, loudly, if
    // either symbol is missing — an oracle bound to nothing reports perfect agreement.
    bool install_oracle(gb::Machine& machine, const gb::SymbolTable& syms, std::string& error);

    void observe(const game::Snapshot& s);

    const CollisionTally& tally() const { return tally_; }

    // Prints the verdict WITH its denominators and its blind spots. Returns false if the run
    // falsifies the rule, or if it tested nothing — "0 disagreements out of 0 moves" is not a pass.
    bool report() const;

  private:
    const world::RomData* rom_ = nullptr;
    bool have_prev_            = false;
    game::Snapshot prev_{};
    CollisionTally tally_{};
    // Filled by the hook during a frame, drained by the next observe().
    std::vector<std::pair<std::uint8_t, std::uint8_t>> oracle_de_;
    // `c` is the C register at the call: the door path branches on it, so a capture without it
    // cannot evaluate that branch. See world::DoorContext for what C actually carries.
    struct Pending {
        std::uint8_t mode;
        std::uint16_t attr;
        std::uint8_t d, e, c;
    };

    // getRoomMetaTileAttributes (bank00:$16af) against the last observed room, for the door path.
    std::uint16_t metatile_attr(std::uint8_t d, std::uint8_t e) const;
    Pending pending_{};
    bool have_pending_        = false;
    bool pending_is_player_   = false;
    std::uint8_t pending_obj_ = 0xFF; // wObjectIDCopy at the CALL, re-checked at the verdict

    // In flight across getObjectPositionAndCollisionInfo ($0678 -> $0694). The bytes are read at
    // ENTRY, from the object's own memory, because that is what the routine reads; re-reading them
    // at the return would compare the formula against whatever the object has become since.
    bool have_origin_          = false;
    std::uint16_t origin_base_ = 0;
    std::uint8_t origin_x_ = 0, origin_y_ = 0;
};

} // namespace ffa::probe
