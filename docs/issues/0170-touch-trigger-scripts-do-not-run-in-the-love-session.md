---
id: 170
title: Touch-trigger scripts (SCRIPT_AT_POS) do not run in the LÖVE session
status: open
symptom: Walking onto a door or trigger metatile does nothing; Topple's door from 00(8,7) and its exit from 0E(0,1) run only when love/app/room_load_selftest.lua starts their scripts directly.
tags: love,room,scripts,touch,maps,S004,S017
created: 2026-10-09
updated: 2026-10-09
state-items: S004, S017
---

## Guest behaviour

`tileScriptOrSpikeDamage` `00:1700` runs for the metatile under the player's collision probes (callers
`00:0ba0`, `00:184a`, `01:5d53`). When the metatile's attribute word has bit 15 set, and
`wMainGameStateFlags` bit 1 is clear, it builds `(Y<<4)|X` from the metatile cell, takes the room's
script list at room entry +2 through `call_00_2617` (bank `wMapTableBankNr`), scans `(pos, SCRIPT_IDX)`
triples until `$FF`, and calls `runScriptByIndex` with the probe's direction in `A` and collision flags
in `C`. Scripts gate on `sIF_TRIGGERED_ON_BY $c9`, the player's body. Without bit 15 the same word's
bits `$3000` are spike damage.

## Measured

Map $00 room (8,7) lists `SCRIPT_AT_POS 1, 4, script_0271` (byte `$14`); its metatile at x=4, y=1 is
`$70` with attribute `$8530`. Map $0E room (0,1) lists `7, 7, script_0291`; metatile `$5e`, attribute
`$8530`. The cell at x=1, y=4 of 00(8,7) is `$06`, attribute `$07c0`, so the byte is `(Y<<4)|X`.
`love/assets/room_scripts.lua` decodes the room entry's script index only, not the list at +2.

## Plan

Decode the per-room touch list in `love/assets/room_scripts.lua` beside the entry script. Run it from the
player movement step at the probe cells the guest uses, through the same story start
`App:start_room_story` that `room_load_selftest` uses, with `$c9` as the trigger. Prove it by walking
into 00(8,7)'s door and reaching 0E(0,1) without starting the script by hand. That run then stops at
`$EC` (issue 0169).
