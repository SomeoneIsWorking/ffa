---
id: 54
title: Map $0f room (3,0) programmes palette block 234, which is in no table row
status: open
symptom: After a full --goto-script warp to map $0f (3,0), CGB palette RAM matches ROM block 234 exactly, but the bias-$61 palette table holds 46 for that scene and 234 appears nowhere in map $0f's row (max 89). Every other settled room on 13 maps now matches.
tags: dx,palette,re
created: 2026-08-12
updated: 2026-08-12
---

## What is measured

The warp is exonerated first: `--goto-script` reports `map $0f (3,0) after 34 frames, script ended
43 frames later, state now $00`, and `wMapNumber/wRoomX/wRoomY` read $0f/3/0 afterwards. So the
room loaded and the load finished.

    room            table(bias $61)   true block   table scores
    map $0f (3,0)         46             234          5/64
    map $0f (1,0)         43              43         64/64
    map $0f (0,7)          0 (sentinel)   31         64/64 via the sentinel rule
    map $0f (4,5)          0 (sentinel)   31         64/64 via the sentinel rule

So three of the four map-$0f rooms tested are correct and this one is not. It is not a map-wide
fault.

## What is ruled out

* **Not the sentinel rule.** The table holds 46, not 0.
* **Not a stale palette.** The pre-warp palette is block 0; 234 shares only 8 of 64 bytes with it.
* **Not a mid-fade read.** The script ran to `scriptOpCodeEND` and the state is back to $00, the
  same protocol under which 19 other rooms score exactly.
* **Not a second table with the same shape.** A search over the whole image for ONE 16x256 table
  satisfying all seven confirmed truths plus this one returns **0 bases at any alignment**, so no
  single table of that shape explains both this room and the rooms that already work.

## What it could be, untested

234 is outside the value range of every row in the bias-$61 table (map $0f's max is 89), so
whatever supplies it is not that table. Candidates: a script that sets the palette for this
particular scene (the room-overlay mechanism already known to rewrite cells after a load), or a
per-room override list, or the DX patch relocating this map's palette data the way it relocates map
$07's ROOM data to bank $18 (issue #47).

## Why it is worth chasing rather than tolerating

One room out of 1100 is small, but the mechanism it hides may not be — if a script can set a
scene's palette, then any room a script touches is outside the static derivation, and the derivation
currently claims to cover the whole world.

### Note (2026-08-12)
## The mechanism is now decompiled, and this room is NOT alone

Reading the DX patch's own code (claim C059) settled the general chain and narrowed this issue.

**Ruled out, with evidence:**

* **Not a bad table read.** After the warp, the value the ROM itself left in `[$dc02]` is 46 —
  exactly what the derivation reads. The table and its indexing are right; the divergence is
  downstream of `[$dc02]`.
* **Not the $7f sentinel.** That path (bank $11:$4020 `cp $7f`) applies to 6 rooms in the world and
  this is not one of them.
* **Not an invalid or unused room.** It decodes to 18 distinct metatiles with real content.
* **Not the 0 sentinel** (bank $10:$405e, 0 -> $1f).

**The new lead: 234 is not unique to this room.** The two $7f-sentinel rooms tested — map $02 (0,0)
and map $04 (0,0) — ALSO programme block 234, from the same boot state. So 234 is what some
run-time-computed path yields under these conditions, and map $0f (3,0) reaching it while holding a
plain table value of 46 means a second override exists that this issue has not yet found. Candidate
readers of `[$dc02]` not yet decoded: bank $10:$7f90 (subtracts 6 or 10), bank $17:$7ad1 (compares
$05/$0d/$17). bank $16:$7a00 was checked and is unrelated — it writes $dc01, not $dc02.

**Why the corpus cannot settle it yet:** every warp in this session starts from the same boot state,
so anything keyed on live progress ([$d7d4], [$c00c]) is pinned to one value across all 20 dumps.
Two rooms with different table values giving the same 234 is exactly what that blind spot looks
like.

### Note (2026-08-12)
## NARROWED: the table is right, and a LATER upload overrides it

Found by watching `$ff69` (CGB palette data) with the writer-novelty watch, which is what made this
visible — the old flat cap showed 8 of 4025 changes, all from one uploader, and could not name the
caller that mattered.

**The uploader is `bank $10:$40bc-$40ca`**, a six-store unrolled copy that reads through `HL`. So
the source address is visible directly, and the resting palette is whatever the LAST upload read:

    map $0f (1,0)  table 43 -> $4bc0   final upload read $4bc0   MATCHES, room is correct
    map $0f (3,0)  table 46 -> $4c80   final upload read $7b80   block 234, the anomaly

**$4c80 IS uploaded during (3,0)'s load** — it appears among the distinct `HL` bases ($4c, $7b, $7d,
$7e). So the table's answer is fetched and then superseded. This is a sequence of uploads, i.e. a
fade or a post-load effect, not a wrong table read.

**A correlation worth chasing:** `DE` differs between the two final uploads — `DE=$0f38` for the
correct room, `DE=$0038` for the anomalous one. The high byte is $0f for the room that lands on its
table block and $00 for the room that does not.

**What is now excluded:**

* the selector table and its indexing (the ROM's own [$dc02] agrees with the derivation, 4 of 4)
* the 0 sentinel and the $7f sentinel (this room takes neither path)
* `bank $10:$4050`, traced: exactly ONE bank-$10 hit during the whole warp, entered with A=0
* `bank $16:$7a00`, which writes $dc01 not $dc02

**Next:** find the caller of $10:$40bc that passes HL=$7b80, and what sets DE's high byte. The
addresses $7b80/$7dc0 sit above the region the table's values can reach (map $0f's row maxes at 89,
i.e. $4100+89*64 = $61c0), so blocks 234/243 are reachable only by a caller that computes an address
rather than a selector.
