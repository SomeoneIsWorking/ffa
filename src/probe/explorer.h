// Plays the game well enough to collect rooms, without a human.
//
// The old autopilot was a frame-timed random walk and managed one room in three thousand frames,
// which is why every coverage question ended up needing someone to sit and play. This one reads
// the world instead: where the player is, which rooms it has already seen, and — from
// world/collision.h, the rule read out of the ROM — which way it can actually walk.
//
// IT ONLY PRESSES BUTTONS. Nothing here writes guest memory or registers; every effect on the game
// is one a player could produce with a d-pad. That keeps it usable as evidence: a run driven by
// this is a real play session, so what it harvests is as good as what a human would harvest.
//
// LEARNED OBSTACLES, because the rule is a prior and not an oracle. The collision transcription is
// verified on 220 of the game's own calls but the door path is unread, so `kDoorDependent` covers
// 1040 of 1864 metatiles — most walls AND every doorway. Planning purely from the rule would
// either refuse to leave the room or walk into walls. So the rule picks the direction and
// OBSERVATION overrides it: a direction that fails to move the player is remembered as blocked for
// that spot, and the explorer tries elsewhere. That is also why this doubles as collision
// evidence — it is constantly testing the rule against the game.
#pragma once

#include <array>
#include <cstdint>
#include <map>
#include <set>
#include <string>

#include "game/state.h"
#include "gb/machine.h"
#include "world/rom_data.h"

namespace ffa::probe {

struct ExplorerStats {
    int frames = 0;
    int rooms_seen = 0;
    int room_changes = 0;
    int steps_taken = 0;      // frames where the player actually moved
    int stuck_events = 0;     // gave up on a heading because nothing happened
    int learned_blocks = 0;   // (spot, direction) pairs observation ruled out
    int replans = 0;
    int skip_offscreen = 0, skip_scroll = 0;
    // Frames where wMainGameState was not $00, i.e. the game was NOT accepting movement. Counted
    // separately from skip_offscreen because the two look nothing alike from the outside: a dialog
    // in the overworld leaves the player object standing in the room, so "is the slot in use"
    // answers yes all the way through it.
    int skip_frozen = 0;
    // Of the moves can_step REFUSES, how many were refused by the half-tile parity branch rather
    // than by a solid cell. The parity rule is verified against calls the game MADE (claim C028's
    // 1345/1345), but a planner asks about positions the movement code may never produce — so if
    // this dominates, the planner's 8-pixel grid is the wrong node set, not the rule.
    mutable long blocked_half_parity = 0, blocked_solid = 0;
    // Half-tile refusals overridden by --exercise-parity, i.e. steps taken FOR the evidence.
    mutable long parity_entered = 0;
    // WHAT HAPPENS TO A PLAN. Five substantive changes to plan() produced bit-identical runs, so
    // the question stopped being "what does the planner choose" and became "does its answer reach
    // the buttons". Every heading plan() returns ends exactly one of these ways.
    long plan_none = 0;            // plan() had nothing to suggest
    long plan_ended_stuck = 0;     // dropped by the stuck detector without the player moving
    long plan_ended_room = 0;      // the room changed — the plan did its job
    long plan_ended_maxhold = 0;   // replaced after kMaxHold frames, still in the same room
    long plan_frames_held = 0;     // total frames a heading was the live one
    std::array<long, 4> plan_dir{};      // what plan() returned, by direction
    std::array<long, 4> pressed_dir{};   // what was actually pressed, by direction
    // PER ROOM, WHICH SIDES ARE SEALED. The aggregate edge audit says the rule allows 2872 outward
    // steps across 87 room-entries, which sounds like plenty and is compatible with the explorer
    // being confined to six rooms — because a room can have three open sides that all lead back
    // where it came from and one sealed side that is the way on. This records, per distinct room,
    // which of the four sides the rule permits NO outward step on, and which sides a transition
    // was actually observed through. The difference between those two is the list of places to
    // look, which is what issue #41 needs and what a total could never give.
    struct RoomSides {
        std::uint8_t rule_open = 0;   // bit per dir: 0 east, 1 west, 2 north, 3 south
        std::uint8_t used = 0;        // sides a room change was actually observed through
    };
    std::map<std::uint32_t, RoomSides> sides;
    // THE SHAPE OF THE ROUTE, not its size. "6 distinct rooms, 101 room changes" reads like an
    // explorer working a six-room pocket. The actual route was two rooms ping-ponging 96 times
    // with four warps punctuating it, and no total could show that — the number a summary reports
    // has to be able to distinguish a tour from an oscillation, or it is describing something that
    // did not happen. Recorded as the full ordered transition list, because it is one entry per
    // room change (101 in a 20000-frame run) and capping it would cap the interesting case.
    std::vector<std::uint32_t> route;
    // WHICH state held it, by value. "72% frozen" is not actionable; "$10 for 4200 of those
    // frames" names a script, and $11/$0f name the menu. Sized 256 because the field is one byte
    // and a value nobody predicted is exactly what this is for.
    std::array<int, 256> frozen_by_state{};
    int unstick_presses = 0;
    // What the RULE says, counted over every (cell, direction) the planner asks about. Without
    // this a planner that thinks the whole room is a wall looks exactly like one that cannot find
    // a goal, and both look like "the explorer is stuck".
    mutable long rule_passable = 0, rule_blocked = 0, rule_declined = 0;
    // Issue #38's outstanding measurement: over the rooms actually entered, how many outward steps
    // does the REAL door path allow versus the doorway heuristic. Zero from the real path explains
    // the whole regression without needing a mechanism for it.
    int rooms_audited = 0, edge_cells = 0, edge_real_open = 0, edge_heur_open = 0;
    // Scored against exits the GAME performed — the positive class. Meaningless without the edge
    // audit beside it, since a rule that permits everything gets all of these right.
    int real_exits = 0, real_exits_real_rule = 0, real_exits_heuristic = 0;
    int unstick_in_menu = 0;   // of those, how many were pressed while the game held the input
};

class Explorer {
 public:
    // `rom` supplies metatile attributes. Returns false if it is not loaded, rather than wandering
    // blind and reporting the result as coverage.
    // Varies the planner's tie-breaking. --wander-seed reaches the explorer through this;
    // before it did not, and three seeds produced three BIT-IDENTICAL 40000-frame runs while
    // the flag's help text promised they would differ.
    void set_seed(unsigned seed) { rng_ = 0x1234567u + seed * 2654435761u; }

    // WALK ONTO HALF-TILE TERRAIN ON PURPOSE, to generate evidence the default route cannot.
    //
    // The planner refuses a half-tile cell outright, which matches the rule for the quadrant it
    // asks about and creates a SELF-FULFILLING BLIND SPOT: the explorer never steps there, so the
    // GAME never calls checkTileCollision on one, so the rule's second stage (bank00:$1a0b) has no
    // real-play evidence -- and check-collision.sh has been asking for a fixture that exercises it
    // since it was written. Measured on 8000 frames of dx.state: default 1562 exact call(s) with 0
    // half-tile; with this on, 1696 call(s) with 149 half-tile, all agreeing.
    //
    // OFF by default, because the refusal is the faithful answer for a planner and this is a
    // coverage mode, not a correction. Being optimistic here is safe in the way claim C030
    // describes: the game rejects a step it does not like, and observation records the block.
    void set_exercise_parity(bool on) { exercise_parity_ = on; }

    bool bind(const world::RomData* rom, std::string& error);

    // Call once per frame, before run_frame(). Sets or clears the d-pad.
    void step(gb::Machine& machine, const game::Snapshot& s);

    const ExplorerStats& stats() const { return stats_; }
    void report() const;

 private:
    // A heading, in the dispatcher's own bit order (bank00:$06fc): E, W, N, S.
    enum class Dir : std::uint8_t { kEast, kWest, kNorth, kSouth, kNone };

    // What to press when the player will not move. `age` is how long it has been stuck, and the
    // caller passes its own counter so the off-screen and in-world cases share one policy.
    // `in_world` decides whether START is in the rotation — see the body for why it must.
    void unstick(gb::Machine& machine, const game::Snapshot& s, int age, bool in_world);

    // Can the player step OUT of the 8-pixel cell (bd, be) heading `dir`? Reproduces the game's
    // whole coordinate chain, which is the part that has to be right — see the body.
    bool can_step(const game::Snapshot& s, int bd, int be, int dir) const;

    // Ask both rules whether the room can be LEFT, and count. See the body.
    void audit_edges(const game::Snapshot& s);

    // Score both rules against an exit the game just performed. See the body.
    void score_real_exit(const game::Snapshot& s);
    bool learned_blocked(std::uint32_t rk, int d, int e, int dir) const;
    // Breadth-first over the room's 20x16 grid of 8-pixel tiles. Returns the first step of a route
    // to the best goal it can reach, or kNone if it cannot reach anything worth going to.
    //
    // Greedy heading selection was tried first and oscillated: it could see one step ahead, so a
    // doorway two tiles away lost to a wall directly in front. A room is small enough that an
    // exhaustive search costs nothing, and 43% of real room cells are plainly walkable by the rule
    // (measured over 34 harvested rooms), so there is a real graph here to search.
    Dir plan(const game::Snapshot& s);

    const world::RomData* rom_ = nullptr;
    ExplorerStats stats_{};

    std::set<std::uint32_t> visited_rooms_;
    // (room, tile, direction) triples that did not move the player. Keyed tightly so the memory is
    // per-spot: a wall blocks one cell, not the whole room.
    std::set<std::uint64_t> blocked_;

    Dir heading_ = Dir::kNone;
    Dir came_from_ = Dir::kNone;   // the way back into the room we just left
    int held_ = 0;             // frames the current heading has been held
    int since_move_ = 0;       // frames since the player's position last changed
    std::uint8_t last_x_ = 0, last_y_ = 0;
    std::uint32_t last_room_ = 0xFFFFFFFF;
    game::Snapshot prev_snapshot_{};   // the room as it was BEFORE the change
    int off_frames_ = 0;
    // The NEIGHBOURING room's grid, decoded from the ROM and cached per (map, room). This is what
    // lets a boundary cell be judged by whether the terrain CONTINUES on the far side instead of
    // by where a doorway usually sits. It became possible only once RomData learned to decode room
    // grids; before that the planner could see nothing outside the room it was standing in.
    bool exercise_parity_ = false;   // see set_exercise_parity
    mutable std::map<std::uint32_t, std::vector<std::uint8_t>> neighbour_cache_;
    // Is the metatile just across this boundary walkable? False when there is no such room, when
    // it does not decode, or when the far cell is solid.
    bool far_side_open(const game::Snapshot& s, int d, int e, int dir) const;

    int frozen_frames_ = 0;   // consecutive frames with wMainGameState != $00, for the unstick pulse
    int still_ = 0;   // frames since the player last moved, NOT reset by re-planning
    std::uint32_t rng_ = 0x1234567u;
};

}  // namespace ffa::probe
