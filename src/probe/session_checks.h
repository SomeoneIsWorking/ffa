// Two checks that run beside a session rather than inside it.
//
// Both are OBSERVATION, not gameplay: cross_check_against_oam compares two independently-produced
// views of the same state, and apply_wander only presses buttons a human could press. Neither
// reaches into the guest to change anything.
//
// They live outside main.cpp because they are the project's evidence-gathering, not its plumbing,
// and evidence-gathering that only exists inside a 500-line main() is evidence nothing can test.
#pragma once

#include <cstdint>
#include <span>

#include "game/state.h"
#include "gb/machine.h"

namespace ffa::probe {

// Cross-check: the entity table lives in WRAM and is maintained by the game's logic; OAM is written
// by the game's own sprite code from that same table. They are produced by different code paths, so
// agreement between them is real evidence that the struct offsets are right — whereas reading the
// table and then believing it proves nothing. Reported as numbers, always, including the
// denominator: "no mismatches" out of zero comparisons is the failure this exists to catch.
void cross_check_against_oam(const game::Snapshot& s, std::span<const std::uint8_t> oam);

// Walks the player around so rooms can be collected without a human at the controls. Deliberately
// dumb, and deterministic (an LCG keyed on the segment number) so a harvest run reproduces. The
// goal is COVERAGE of whatever is reachable, not a route.
void apply_wander(gb::Machine& m, int frame, int seed);

}  // namespace ffa::probe
