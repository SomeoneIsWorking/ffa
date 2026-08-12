---
id: C047
kind: claim
status: holds
created: 2026-08-12
tags: re,map-extract,template
depends: third_party/FFA-Disassembly/src/bank00.asm, tools/extract/ffa_rom.py#decode_template_room
---

## Claim

Issue #43's door mismatch is not a decode fault: loadRoomMetaTilesTemplated leaves the door you WALKED THROUGH open, so a scrolled-into room keeps the template's metatiles

## Evidence

Read out of bank00:$255d, not fitted. loadRoomMetaTilesTemplated pushes DE then HL and later pops DE then HL, which SWAPS them (DE := HL_in + 2 = the door-value table, HL := DE_in = the door bytes). It passes A through objectReverseDirection ($29e4: swap bits 0/1, swap bits 2/3) into C, and the door loop does 'srl C / jr C, .jr_00_25ab' — when the bit shifted out is SET the door is recorded OPEN in wDoorStates and the value table is SKIPPED, so the TEMPLATE's own metatiles stand. The two callers differ exactly there: $2778, the loadMap path, does 'ld A,$00' so no door is open; $26b9, the room-change path, does 'ld A,C' with a live direction. PREDICTION MADE AND TESTED STATICALLY, with no save state and without reaching either room: if the south door was left open then the bare template must already hold the game's values. It does — map $04 room (4,0) and map $06 room (3,1) both have $52 at cell (4,7) and $53 at (5,7) in the template, exactly what the game showed, where the door-value pass writes $42/$43. Sweeping entry_dir 0..15 through the ported decoder reproduces the game's grid for every direction with bit 2 set (north) and only those, which reverses to bit 3 (south) — the side walked in from. Ported as decode_template_room(entry_dir=0 default). check_harvest_grids.py now scores TEMPLATE maps 2080/2080 cells across five maps, up from 2074/2080, with the two rooms reported as explained at entry_dir $4 rather than as divergences.

## What would falsify it

the entry direction the game actually used was INFERRED from the grid matching, not observed — no trace confirms wDoorStates or the A register at $26b9 for those specific visits. Falsified if a live trace of $255d in either room shows a C that does not have the south bit set, or if a harvested room is found that no entry_dir reproduces. Note both rooms independently landed on the same direction ($4) and every bit-2 direction gives the same answer, so the evidence pins the AXIS, not the exact bitmask the caller passed.
