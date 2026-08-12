---
id: C028
kind: claim
status: holds
created: 2026-08-11
tags: collision,re
depends: src/world/collision.cpp#tile_collision, src/probe/collision_check.cpp#observe
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

On encoding-0 maps the door branch ($1991-$1a0a) reduces to the C register plus one metatile's $08 bit: getDoorStatus early-returns, bits 0/1 of C select a horizontal test at $19bc, and everything else takes the vertical test at $19f1.

## Evidence

scripts/check-collision.sh on tests/fixtures/enemies.log: 46 land calls with (attr & $30)==0, 29 on encoding-0 maps, all 29 answered and all 29 AGREED with the Z flag the game itself branched on; 0 disagreements. Inputs are the guest's own A/HL/D/E/C read at $190f, not reconstructed. Six non-equivalent mutations of the branch each fail tests/world_tests.cpp.

## What would falsify it

A run where an encoding-0 door call DISAGREES (the gate prints 'DOOR PATH ... N DISAGREED' and exits non-zero). Also falsified if the 29 agreements turn out to be dominated by one C value or one direction — the claim is about the whole branch, and enemies.log is one fixture on maps $01/$04. Check the spread before leaning on it.

## Re-confirmed 2026-08-11

Re-measured on a 200,000-frame autonomous session (dx.state, map $01, --explore --check-collision): 456 door calls, 456 answered, 456 agreed, 0 DISAGREED. Sub-branch spread on enemies.log is 18 horizontal ($19bc) / 11 vertical ($19f1), so the falsifier's 'dominated by one branch' concern is checked and does not hold. Same run: 1163 exact calls total, 1163 agreed, 0 disagreed, 0 unanswerable, with 425 half-tile calls.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: ./scripts/check-collision.sh PASS, 266 exact calls, 0 disagreements, scored against the guest's own registers and the flag the caller branched on rather than a reconstruction.
