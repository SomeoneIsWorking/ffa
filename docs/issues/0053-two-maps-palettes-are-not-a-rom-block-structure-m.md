---
id: 53
title: Two maps' live palettes are not a ROM block — structure matches, intensities shifted
status: open
symptom: With the machine warped into map $08 (1,4) or map $0e (1,5), the CGB palette RAM matches the predicted selector block in only 10 of 32 and 7 of 32 colours, while six other rooms across five maps match 32/32.
tags: dx,palette,re,unsettled
created: 2026-08-12
updated: 2026-08-12
---

## What was measured

`--goto` puts the machine in a room by running the ROM's own loader, then `--dump-palettes` is
compared against `dx_attrs.palettes_from_rom(selector)`:

    EXACT      map $09 (4,2) sel 0 · $0b (0,0) sel 0 · $0a (1,1) sel 0
               map $00 (10,9) sel 5 · $03 (2,2) sel 10 · $0d (0,1) sel 8
    MISMATCH   map $08 (1,4) sel 8 -> 10/32
               map $08 (6,5) sel 8 -> 10/32
               map $0e (1,5) sel 4 ->  7/32

Map `$0d` (0,1) also predicts selector 8 and matches 32/32, so "selector 8 is wrong" is ruled out.
It is per-MAP, not per-selector.

## What it is not

* **Not a fade.** 45 settle frames after the warp changed nothing; 8 frames gave the same numbers.
* **Not an index error.** If the page table were being read one map off, the live palette would
  match some OTHER block exactly. It matches none — best case 13/32 across all 32 blocks.

## The shape of the difference

The STRUCTURE survives. Where the prediction repeats a colour across slots, the live palette
repeats a colour in exactly those slots — map $08's predicted `(14,14,23)` appears at pal1[1],
pal2[0] and pal3[1], and the live palette has `(16,25,22)` in the same three places. The
intensities differ, unevenly: map $0e pal0 is uniformly brighter than predicted, pal1 is not.

That reads like a runtime TRANSFORM of a block rather than a different block — a per-map tint, a
lighting state, or a second table applied on top.

## Running the full six steps was ATTEMPTED and does not work yet

The obvious next move — run all six steps instead of just `drawRoomFromMap` — was tried and
reverted. It is written down here because the three failures each taught something and the next
attempt should not rediscover them.

**1. Whole frames are the wrong granularity.** `call_guest` originally ran `run_frame()` until the
PC reached the sentinel. A routine that rets in microseconds then leaves the rest of the frame
executing whatever `$0038` leads to. One call survived that; six chained did not.

**2. The game's main loop runs FROM the VBlank handler.** With interrupts live, an interrupt taken
mid-call buries the call's stack frame under a loop that never rets. The diagnostic that showed it
was worth adding: the failure message now reports where the PC actually ended up, and it was
`$1fd6` in bank 2 — the game's own main loop, not anywhere in the routine.

**3. The CPU is usually HALTED when you hijack it.** Masking interrupts to fix (2) made it worse:
the game spends most of a frame halted waiting for VBlank, `set_registers()` does not clear
SameBoy's `halted` flag (it needs `GB_INTERNAL`, which this port deliberately does not take), and
a halted CPU with `IE = 0` never executes again — 2.4 million steps with the PC pinned at `$1fd6`.
Stepping with interrupts on until the PC moves, and only then masking, gets steps 0-3 through.

**Where it stops.** Step 4, `loadMapInstantFinalSetup`, leaves the CPU wedged with the PC in WRAM
at `$cf5e`. Not diagnosed. Note that step 4 takes `BC` = the PLAYER'S TILE, not the map and room —
the script opcode's operands are four bytes, `map, room, playerY, playerX`, and each step re-reads
`BC` from a script pointer that `drawRoomFromMap` advances by two. Driving the steps individually
means supplying that by hand, and the wedge may well be a consequence of getting it wrong.

`--goto` therefore still runs the single step that lands the room. **So this issue remains
unresolved in the same way it was: the mismatch is real, and whether it is the ROM or the warp is
still open.** The six rooms that match 32/32 went through the identical warp, so whatever it is, it
is not something the warp does to every room — but that is an argument, not a measurement.
