---
id: 8
title: Player is object slot 4, not slot 0
status: resolved
symptom: The state view reported the player parked at (248,0) while the game clearly drew him mid-screen; every slot looked identical
tags: state-view,entities,correction
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** `kPlayerSlot = 0` was assumed from the layout comment on `wObjectRuntimeData`, not read from the code.

**Ground truth:** `createPlayerObject` (bank01:5090) does `ld C, $04` before `destroyObject`, then `createObject` with `C = $c9` and `playerMetaspriteTable`. The player is **slot 4**, and its collision byte is **$c9**.

**Corroborated by observation:** replaying a recorded session, slot 4 is the only slot whose X/Y tracks the d-pad, and it carries $c9. `Snapshot::player_slot_looks_right()` now asserts that byte so a layout change surfaces instead of silently shifting the player.

**Related trap:** unused slots are parked at (248,0) with their facing byte still set, so `active()` (facing != $ff) is NOT 'visible'. Use `onscreen()`. Comparing parked slots against OAM guarantees mismatches and buries the signal.
