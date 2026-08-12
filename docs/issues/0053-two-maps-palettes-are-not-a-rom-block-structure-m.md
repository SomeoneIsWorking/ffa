---
id: 53
title: Two maps' palettes are not a ROM block — confirmed real, the warp is excluded
status: fixed
symptom: With the machine warped into map $08 (1,4) or map $0e (1,5), the CGB palette RAM matches the predicted selector block in only 10 of 32 and 7 of 32 colours, while six other rooms across five maps match 32/32.
tags: dx,palette,re
created: 2026-08-12
updated: 2026-08-12
---

## FIXED — the palette selector has its own table, and the port was reading the wrong one

**Root cause.** Bank `$11` holds TWO 16x256 tables of identical shape, `$2000` apart:

    bank $11:$4100   bias $41   ATTRIBUTE page  -> which of bank $12's tables gives a tile its palette index
    bank $11:$6100   bias $61   PALETTE  block  -> which 64-byte block of bank $10 the 8 BG palettes come from

Both are indexed the same way, `[(map & $7f) + bias][scene_id]`. The port derived ONE selector, at
bias `$41`, and used it for both lookups.

**THE BLAST RADIUS IS THE WHOLE WORLD, and the first version of this write-up understated it.**
Swept over the 1100 real rooms of all 16 map room tables: **the two tables differ on 872 of them
(79.3%)**, and every one of the 16 maps is affected — map `$00` 224 of 256 rooms, `$02` 64 of 64,
`$08` 49 of 56, `$0e` 47 of 64. What made this look like a two-map bug is that the tables agree at
the particular rooms that happened to have live palette dumps (`$00` (10,9)→5 both, `$03` (2,2)→10
both, `$09` (4,2)→0 both, `$0b` (0,0), `$0a` (1,1), `$0d` (0,1)) — **an accident of which six rooms
had ever been dumped, not a property of those maps.** So the corpus was not merely thin, it was
systematically unable to see this: six of the eleven dumps sat on agreeing rooms.

**What else was checked for downstream damage.** C039 (4952/4960 cells over 62 harvested visits)
measures the per-cell palette INDEX, which comes through the attribute page at bias `$41` and is
untouched — it stands. C056 (the by-eye sweep over all 16 maps) does NOT: its 64 renders were
judged in the wrong colours, so its shape findings survive and its colour findings are void, and a
caveat saying so is now on the claim.

**Issue #51: the first answer here was "not affected", and that was WRONG.** The 109 rooms do hold
the same table value under both tables — zero changed their zero-ness — and I concluded from that
that #51 survived. It does not: **0 is a SENTINEL and the game programmes block 31**, so none of
those 109 rooms uses block 0 and none of them is white-on-black. Checking that the value was
unchanged was not the same as checking what the value MEANS, and the distinction is the whole bug.
See #51's reversal.

**How it was found.** Not by more warping. Three settled live palette dumps were searched against
the WHOLE 1 MiB image for an exact 64-byte match: each matched exactly one place, and every one was
a properly aligned block of the same bank-`$10` table (indices 32, 29, 0). So the palettes were
never transformed and never absent — only the index was wrong. Searching the image for a base
offset whose `[map][scene]` satisfied all three truths at once returned bank `$11:$6100`.

**Verification, with its denominator.** Every saved live CGB-palette dump, 11 of 15 (the other four
have no map/room in their filename), across 7 of the 16 maps:

    before  192/352 colours  — 5 dumps wrong (both map $08 rooms x3, map $0e x2)
    after   352/352 colours  — 0 wrong, including all 5 the old derivation got wrong

What this CANNOT see: 9 maps (`$01 $02 $04 $05 $06 $07 $0c $0f` and title `$07`) have no live dump,
so they are covered by the table's structure and not by measurement. The two derivations agree on
most maps, so a dump on a map where they agree cannot distinguish them — only maps `$08` and `$0e`
are discriminating in the corpus.

**Fixed in three places**, all of which had their own copy of the one-selector formula:
`src/main.cpp` `build_scene_from_rom`, `tools/extract/dx_attrs.py`
(`palette_selector_from_rom`), and `tools/extract/dump_room.py` `dx_colour` — the room rasteriser,
i.e. the extract gate's own oracle was rendering two tilesets in the wrong colours.

**What it looks like.** `scratch/screenshots/pal53/m14-1,5{-OLD,}.png`, the town street rendered by
`dump_room` before and after: roofs go olive-cream → green, walls cream → tan, the door → teal. Not
a cosmetic shift, a different scene's colour set. The caves (`$08`) cannot be rendered this way at
all — `dump_room` refuses template-encoded maps — so that half is covered by the palette numbers
only.

**One claim in this file was wrong and is corrected below**: "Not an index error … it matches none
— best case 13/32". That search ran over partial-warp dumps, not settled ones. On settled dumps
every live palette matches a block exactly, and it WAS an index error.

## CONFIRMED: the instrument is excluded, the mismatch is real

`--goto-script` now warps by handing the ROM a SCRIPT and letting its own engine run it — the same
mechanism the game uses to warp when loading a save. Nothing is called synthetically, all six steps
of the load sequence run in their natural context, and the run waits for `scriptOpCodeEND` to put
`wMainGameState` back to `$00` before anything is read.

    room                partial --goto    full script, ended
    map $09 (4,2) sel 0     32/32              32/32
    map $08 (1,4) sel 8     10/32              10/32
    map $0e (1,5) sel 4      7/32               7/32

Identical. **So `--goto` stopping short was never the explanation**, and this is a real gap in the
palette derivation for maps `$08` and `$0e`. Claims C036-C038 are true of what they were tested on
and do not cover these two maps.

One thing the full path caught that the partial one hid: **the room number changing is not the load
completing.** Read while the script was still running, map `$09` — a room that reads 32/32 when the
load has finished — gave 4/32, because `$f4` is the SHUTTER variant and the palettes were mid-fade.
The wait is now on the script ending, not on the room number, and `--goto-script` fails loudly if
the script never ends.

## What was measured originally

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

**4. The steps do not all want the same treatment.** `drawRoomFromMap` kicks off VRAM copies and
only works with interrupts LIVE (the frame-based call). The short bookkeeping steps only work with
them masked. Mixing the two — frame-based for `drawRoomFromMap`, stepped for the rest — is what
finally got steps 0-3 through cleanly.

**5. `DE` was NOT the cause, and the four-operand reading is confirmed.** The script engine writes
`HL` back to `wScriptPointerLow`/`High` after every opcode (`bank00.asm` `.ret_by_push`, `$3274`),
so `drawRoomFromMap`'s closing `inc HL; inc HL` really does advance the pointer: the opcode's
operands are four bytes, `map, room, playerY, playerX`, and step 4 really does get the player tile
in `BC`. Setting `DE` to the live script pointer for every step changed nothing.

**Where it stops, and why the approach is wrong.** Step 4, `loadMapInstantFinalSetup`, returns into
`MainLoop` (`$1fd5`, `halt`) instead of to the sentinel — the stack comes out UNBALANCED. Its body
branches on `checkForFollower` and `checkForMovingObjects` and those paths pop differently; entered
synthetically, the game state those branches read is not what the real sequence would have set up.

So calling the six steps by hand is the wrong shape of solution, and no amount of register fixing
will make it right. **The next attempt should drive the game's OWN script engine**: point
`wScriptPointerLow`/`High` at four bytes under our control, set the current opcode to
load-room-instant, and let the engine dispatch the sequence frame by frame. Then every step runs in
its natural context, with the stack, `HL`, `DE` and the game state the ROM expects — and nothing
here has to guess at any of them.

`--goto-full` is committed as an opt-in flag in exactly this unfinished state, so the next session
starts from the failure rather than from scratch. Plain `--goto` is untouched and still reproduces
map $09 (4,2) at 32/32.

## The design that replaces it — the GAME ALREADY DOES THIS

Loading a save is a warp, and the game performs it with its own script system rather than by
calling anything directly. `loadSRAMCreateInitScript` (`02:7a7f`) BUILDS A SCRIPT IN WRAM:

    ld   DE, wOpenChestScript3
    ld   A, $f4        ; $f4 = scriptOpCodeLoadRoom  (the disassembly's own comment)
    ld   [HL+], A
    ld   B, $04        ; then copies exactly FOUR operand bytes
    .loop: ...

which independently confirms the four-operand layout deduced from `.ret_by_push`: `map`, `room`,
`playerY`, `playerX`.

Everything needed to do the same thing is now located, all of it statically:

    $f4                 scriptOpCodeLoadRoom, four operands
    $d613 $d623 $d633   wOpenChestScript1/2/3 — WRAM script buffers the game itself writes
    $d8b6 $d8b7         wScriptPointerLow / High, rewritten by the engine after every opcode
    $d86a               wScriptBank, with $0e special-cased (a RAM-resident script)
    wMainGameState $10  selects gameStateScript, the state in which the engine runs opcodes

So: write `$f4, map, room, playerY, playerX` into a script buffer, point the script pointer at it,
set the bank and the game state, and run frames. **The engine dispatches all six sequence steps
itself**, each in its natural context with the stack, `HL`, `DE` and game state the ROM expects —
which is precisely what calling the steps by hand could not reproduce, and why step 4's stack came
out unbalanced.

Remaining unknown: how a script ENDS and hands control back. There is no `scriptOpCodeEnd` in
`rom.sym` under that name; `LoadMapEnd` calls `setScriptMainGameStateBackup`, which suggests the
system backs the state up on entry and restores it, so the terminator may be implicit. That has to
be answered before this is written, because a script with no terminator runs off into whatever
follows it in WRAM.

`--goto` therefore still runs the single step that lands the room. **So this issue remains
unresolved in the same way it was: the mismatch is real, and whether it is the ROM or the warp is
still open.** The six rooms that match 32/32 went through the identical warp, so whatever it is, it
is not something the warp does to every room — but that is an argument, not a measurement.
