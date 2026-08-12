---
id: C045
kind: claim
status: holds
created: 2026-08-12
tags: collision,re,explorer
depends: src/world/collision.cpp#tile_collision, src/probe/explorer.cpp#can_step
reconfirmed: 2026-08-12
verified_at: 2026-08-12 08:13:56
---

## Claim

The collision rule's SECOND STAGE (the half-tile parity branch, bank00:$1a0b) is verified against real play: 149 calls the game itself made, 0 disagreements

## Evidence

check-collision.sh had asked since it was written for a session touching a half-tile cell, and every run reported 0 of N. The cause was not terrain scarcity but a SELF-FULFILLING BLIND SPOT in the instrument: the explorer's planner refuses a half-tile cell outright, so the player never steps on one, so the game never calls checkTileCollision on one, so the branch stays unevidenced. Proven by A/B — removing only the parity refusal from can_step took the exact-call half-tile count from 0 to 149 on the same save state and frame count. Shipped as --exercise-parity (off by default; the refusal is the faithful planner answer, this is a coverage mode). MEASURED, 8000 frames from dx.state under --dx: 1696 player calls to checkTileCollision evaluated on the guest's OWN registers against the flag the caller branched on — 1696 agreed, 0 DISAGREED, of which land branches were 674 open, 149 HALF-TILE, 873 door. RUN AGAINST BOTH CLASSES: dx-cave.state under the identical command reports 1231 calls with 0 half-tile, because no half-tile terrain is in reach there — so the 149 is a property of the route, not an instrument that always says half-tile. Related: tools/collision_classes.py now ranks rooms by the PAIR positions the rule evaluates (it ANDs metatile (d,e) with (d,e+1) at $18c7-$18d4) rather than by half-tile metatile count, which disagree — map $01 room (4,7) holds 6 half-tile metatiles but only 2 pair positions, and map $00 room (11,9) holds 1 and ZERO.

## What would falsify it

SETTLED 2026-08-12 — the counter was split rather than left as an open question, and BOTH land parity sub-branches are covered: of the 149, 73 took $1a28 ((D & E) odd, attr $10 alone) and 76 took $1a20 (((D+1) & E) odd, attr $20 alone), using the same discriminator the rule uses at $1a14. The probe now prints the split on every run and says outright that a zero on either side means that sub-branch is unit-tested only however large the total. So this claim does NOT rest on an aggregate. It would be falsified if a re-run shows either side at zero while the total stays nonzero. Also NOT covered: the WATER half-tile branches ($197d and $1977), which stay at zero real calls because a land-mode player cannot reach them, and this evidence lives outside check-collision.sh's fixtures (a fixture must replay from a COLD BOOT, issue #15, and the explorer cannot clear name entry, issue #6), so a regression would not be caught by the gate until a human-recorded session exists.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12 after can_step gained the --exercise-parity branch and collision_check gained the sub-branch split. Same command, 8000 frames from dx.state under --dx: 1696 exact player call(s) to checkTileCollision, 1696 agreed, 0 DISAGREED; land branches 674 open, 149 half-tile, 873 door; and the half-tile 149 now split 73 via $1a28 and 76 via $1a20, so BOTH land parity sub-branches are covered by real play rather than one hiding inside an aggregate.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12 after the oracle gained four more verdict sites (two NPC in bank 03, two projectile) and the object-identity pairing guard. Figures moved slightly upward because more captures now find their verdict, and the conclusion is unchanged: 8000 frames from dx.state under --dx with --exercise-parity give 1779 exact player call(s), 1779 agreed, 0 DISAGREED; land branches 713 open, 153 HALF-TILE, 911 door; and the 153 split 76 via $1a28 ((D & E) odd) and 77 via $1a20 (((D+1) & E) odd), so both land parity sub-branches remain covered rather than one hiding in an aggregate. The run also reports 0 captures dropped for object mismatch and 0 modes called-but-never-verified, so nothing is being silently excluded from these totals.
