---
id: C027
kind: claim
status: holds
created: 2026-08-11
tags: collision,doors,reimpl
depends: third_party/FFA-Disassembly, src/world/collision.cpp
---

## Claim

The land door path is a direction-of-travel rule keyed on attribute bit $08, and on the five RLE maps it needs no door table at all

## Evidence

Read from bank00. THE C REGISTER IS THE OBJECT'S DIRECTION BYTE, which is what makes the path readable: the movement dispatcher at 00:06fc tests 'bit 0,C -> .east / bit 1,C -> .west / bit 2,C -> .north / else .south' — the same layout as Entity::facing() in src/game/state.cpp (bit0 E, bit1 W, bit2 N, bit3 S) — and nothing on the door path clobbers C, so every 'bit n,C' inside checkTileCollision is asking WHICH WAY THE OBJECT IS MOVING. Bit 7 of that byte is the 'not aligned to the 8x8 grid' flag the state view already documents, not a spare bit. getDoorStatus (00:23b9) returns IMMEDIATELY with B=0 and Z set when wMapEncodingType is 0, before touching C or calling anything — and wMapEncodingType is the first byte of the map table (written at 00:2724 from wMapTablePointer), which is the same field tools/extract/ffa_rom.py reads, so the five maps $00 $01 $07 $0e $0f take that early return. Only the eleven template maps reach checkMovingInPossibleDoorLocation (00:2385), whose own header documents the convention: on a hit Z with A = direction bit NUMBER and C = direction MASK plus bit 7 for the second metatile; on a miss NZ with A=$ff. Its table is doorMetatileLocation+$04, eight 8-byte entries each holding two (x,y) metatile pairs, with C cycling $08/$04/$02/$01 across the eight iterations. When the location IS a door, B is 0 if wDoorStates has that direction bit set, else the door's initial value from wRoomTileDataPointer + A. Inside .land, the branch structure is by DIRECTION: moving E or W goes to 00:19bc, which tests 'ld A,C / rlca / xor A,D / and A,$01' — bit 7 of C against bit 0 of D — while moving N or S falls to 00:19f1, which blocks on odd E and otherwise reads ATTRIBUTE BIT $08 (00:19d3 and 00:1a06, 'ld DE,$08 / call HLandDE'). That $08 is a distinct door-passability bit, not part of the $30 land field. REACHED IN REAL PLAY: instrumenting the collision probe over tests/fixtures/enemies.log records 26 moves through door-dependent cells — 17 on map $01 (RLE, rooms (2,7) and (3,6), doors $02) and 9 on map $04 (template, rooms (4,0)/(4,1)/(5,0)) — so both the early return and the table path are exercised, not theoretical.

## What would falsify it

This is a READ, not a working reimplementation, and must not be cited as the second. It is falsified if a native implementation of this path disagrees with the game on any move — which is the test to build, and nothing here has run it. Specifically at risk: (a) the claim that C survives unclobbered from 00:06fc into checkTileCollision is a static reading of one call chain, and checkProjectileTileCollisions (00:18dd) reaches checkTileCollision by a DIFFERENT route that does write C ('ld A,L / and A,$07 / ld B,A' and a push BC around the call), so projectiles may not obey the same rule; (b) the meaning of attribute bit $08 as 'door passable' is inferred from its use at 00:19d3/00:1a06 and has not been checked against the metatile tables — if $08 turns out to be set on cells that are not doors, the reading is wrong; (c) the eight-entry, 8-byte doorMetatileLocation layout is derived from the loop's pointer arithmetic, not from a labelled table definition. It is also falsified if any of the five maps named as encoding 0 turns out to hold a different value in wMapEncodingType at run time than ffa_rom.py reads statically.

## Corroboration for the $08 reading (2026-08-11)

Falsifier (b) said the "door passable" meaning of attribute bit `$08` was inferred from its use sites and unchecked against the tables. Checked now, over the player's own ROM: **128 of 1864 metatiles carry `$08`, and 124 of those (97%) have land field `$00`** — precisely the class that reaches the door path at `00:1991`. The remaining 4 are 2 at `$20` and 2 at `$30`, which never reach the `$08` test at all because they are decided by `call_00_1a0b` first.

That concentration is not proof — a bit could correlate with blocked terrain for another reason — but the alternative requires `$08` to be almost perfectly aligned with the one land class that consults it, by coincidence. Reproduce with the histogram in `tools/collision_classes.py`.

Still open from falsifier (b): nothing has confirmed that the 124 are *doors* specifically rather than some wider class of conditionally-passable scenery.

## An implementation attempt FAILED, and what it ruled out (2026-08-11)

The RLE branch above was implemented and wired into `scripts/check-collision.sh`, on the premise that maps `$00 $01 $07 $0e $0f` take `getDoorStatus`'s early return. **The gate rejected it: 17 disagreements, exactly the 17 observed door passes on map `$01`.** The code was reverted rather than kept behind a flag — an uncalled transcription whose premise is disproven is dead weight in the source, and this is where the knowledge belongs.

So this is now a NEGATIVE result on file, which is worth as much as the positive:

- **The static map-table byte does not predict the runtime branch.** `wMapEncodingType` is loaded at `00:2724` from the first byte at `wMapTablePointer`, which is what `ffa_rom.py` reads — but nothing verified the runtime value still matches when collision runs, and the behaviour says it does not. **Read `$c3f8` through the symbol table before trusting any encoding-dependent branch.**
- **The likely real path is `$199c`, not `$19d8`.** If `getDoorStatus` returns NZ ("not a door location"), `.jr_00_1991` falls through to `$199c`, which calls `getRoomMetaTileAttributes` for the **single left metatile** and runs `call_00_1a0b` on *that* — so a cell whose ANDed pair is `$00` can still pass when only one of the two tiles is blocking. That mechanism explains the observed passes without any door table, and it is the next thing to read.
- The failing cases are concrete and reusable: map `$01` room (3,6) moving south at D=0..7 E=14 with `attr=$0400`, and room (2,7) at D=8..17 E=10/11 with `attr=$0500`. Any candidate rule must pass these.

The transcription of the `$19f1`/`$19bc` branch itself is not disproven — only the claim that those maps reach it. Recovering it means re-reading `$1991` onward with the runtime `wMapEncodingType` in hand.

## Correction to the section above (measured the same day)

That section blamed the failure on the static map-encoding byte not predicting the runtime branch. **That is wrong, and it was measured wrong within the hour.** `wMapEncodingType` is now bound in the state view and read live at the moment collision runs: all 17 failing moves on map `$01` report `enc 0` and all 9 on map `$04` report `enc 1`, exactly matching the static table. The encoding premise was sound.

So `getDoorStatus` *does* take its early return on map `$01`, control *does* reach `$19d8` and `$19f1`, and the `$199c` path is *not* what those moves take — which demotes reading `$199c` from "next thing to do" to a side branch.

The 17 disagreements stand and are now better localised: the defect is in a VALUE reaching `$19f1` — the `E` tested by `bit 0,E`, the `attr` feeding the `$30` test, or the mode — not in which branch is selected. Every static path traced ends in "blocked", so more listing-reading is not the tool. The decisive instrument is a read-only execution hook at `$19f1` logging C/D/E/HL; `GB_set_execution_callback` is already wired for native overrides, so it is a small build.

Recorded rather than quietly amended because the wrong diagnosis was committed and cited, and because it repeats issue #29's lesson one level up: when a trace and an observation disagree, the *confident* part of the trace is the suspect. Here the confident part was right, and blaming it produced a plausible, well-evidenced, wrong root cause. A failing gate localises a defect; it does not name it.
