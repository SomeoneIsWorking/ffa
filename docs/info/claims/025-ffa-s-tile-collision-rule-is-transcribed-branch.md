---
id: C025
kind: claim
status: holds
created: 2026-08-11
tags: collision,reimpl
depends: src/world/collision.cpp#tile_collision, src/world/collision.cpp#land_class, src/world/collision.h, tools/collision_classes.py
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

FFA's tile-collision rule is transcribed branch for branch from the ROM, and land and water are two-stage half-tile rules — not a single mask

## Evidence

src/world/collision.cpp transcribes checkTileCollision (bank00:190f) with an address beside every branch. Pixel-to-tile is READ, not fitted: getObjectPositionAndCollisionInfo (00:0678) gives D=(y>>3)-2, E=(x>>3)-1, and the disassembly's own header comment states exactly that; the four call sites (00:0716, 074b, 0783, 07ba) add a direction-specific inc, and checkObjectTileCollisions adds one more inc D (00:18c0) after ANDing the two horizontally adjacent metatile words (HLandDE, 00:29b2). Dispatch on collision&7: mode 0 passes everything (00:192f), 2=$100, 3=$400, 4=$200, 6 and 7 block. LAND (00:1983): (attr&$30)==0 -> getDoorStatus path (00:1991), not a block; else call_00_1a0b (00:1a0b) gives $30 open, $10 alone passable iff (D&E) odd, $20 alone the same after inc D. WATER (00:1957) is the identical shape with $c0/$80/$40 testing D alone. Since D,E are 8px units and a metatile is 16px, those parity tests are HALF-TILE walkability. Reach measured over the player's ROM by tools/collision_classes.py: 8 of 8 branches reached across 1864 metatiles (land $00:1040 $10:47 $20:76 $30:701; water $00:1789 $40:6 $80:8 $c0:61), so the second stage is not dead code. tests/world_tests.cpp covers every branch and both parities of each axis; five mutations were confirmed to fail it — reverting to the one-stage rule (6 failures), swapping $10/$20 (6), inverting the parity polarity (12), answering the door path as blocked (2), testing water's parity on the wrong axis (1).

## What would falsify it

This is a TRANSCRIPTION claim, not a behaviour claim, and it must not be read as the second. It is falsified if a probe that walks the player and records where the game actually let it stand disagrees with tile_collision() on any cell whose land field is $10, $20 or $30 — those are the cells this rule fully decides. Cells at $00 are excluded because getDoorStatus is unread and the function returns kDoorDependent rather than an answer; if a future reading of getDoorStatus shows the door path can also be reached from a NON-zero $30 field, this claim is wrong about the branch structure too. It is also falsified if tools/collision_classes.py ever reports a branch reached by 0 metatiles, which would mean the branch was transcribed from a listing this ROM does not contain.

## Verified against real play (2026-08-11)

`scripts/check-collision.sh` replays recorded sessions and requires every move the GAME made to be one the rule permits: **361 moves across both fixtures, 0 forbidden**. The check DISCRIMINATES rather than merely agreeing — replaying `tests/fixtures/enemies.log` with the OLD one-stage rule (`land passable iff attr & $30`) produces **26 disagreements and exit 1**, each the player walking north through a doorway cell (`attr $0008`, x=80) that the old rule called blocked. That is real gameplay falsifying the predicate the port shipped, and it is direct evidence that `(attr & $30) == 0` does not mean blocked.

Two further ROM facts were read while building the check, and both are load-bearing:

- **The tile check is gated on 8-pixel alignment.** At each of the four call sites the sequence is `call getObjectPositionAndCollisionInfo / inc D / and A,$07 / ld A,B / call Z, checkObjectTileCollisions`, and the `A` being masked is that routine's return value, "x position ORed with y position". So FFA tests terrain only when the object sits exactly on an 8px grid point; between grid points a move already in progress simply continues. 2131 of 14611 frames in the enemies fixture are excluded for this reason, and the count is reported rather than silently dropped.
- **`getRoomMetaTileAttributes` (bank00:$16af) clamps before it divides**, and asymmetrically: a coordinate at or past the room edge goes to the FAR edge when bit 7 is set and the near edge otherwise (`$16bb bit 7,E`), then `srl` converts 8px tiles to metatile coords.

**What this does NOT verify, and the gate says so in its own output:** 0 of the 361 tested moves crossed a half-tile cell, so real play has verified the coordinate chain and the FIRST stage only. The second stage — the branch this whole rewrite exists for — remains covered by unit tests alone. `tools/collision_classes.py` lists where that terrain is (maps $00/$01 have 25 land types each; every map has at least one). The claim is not re-verified until a fixture crosses one.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: ./scripts/check-collision.sh PASS — 266 calls the game itself made to checkTileCollision, evaluated on its own inputs against its own answer (the Z flag it branched on), 0 disagreements. UNCHANGED CAVEAT, restated because it is the claim's real limit: 0 of those 266 touched a half-tile cell, so the SECOND STAGE at bank00:$1a0b is still covered by unit tests only, and modes 0/2/3/4/6/7 are transcribed against no real-play evidence.
