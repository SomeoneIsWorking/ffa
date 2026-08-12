---
id: C054
kind: claim
status: holds
created: 2026-08-12
tags: world,authoring,re,metatiles
depends: tools/extract/world_census.py#tileset_key
reconfirmed: 2026-08-12
verified_at: 2026-08-12 11:54:21
---

## Claim

The 16 maps share only FIVE metatile tilesets, so a metatile index names a different picture on different maps and an authoring decision is per TILESET, not per map

## Evidence

Read straight out of the 16 map headers at 08:$4000, not inferred from the art: grouping maps by (metatile_addr, metatile_count, gfx_bank, gfx_addr) gives exactly five groups, and the maps in a group share the LITERAL SAME table address, so they are not merely similar. caves 08:$4938 x$7b gfx 0c:$7000 -> maps $08-$0d; indoor 08:$46b0 x$6c gfx 0c:$6000 -> $02-$06; outdoor 08:$40b0 x$80 gfx 0c:$4000 -> $00,$01; a SECOND $80 set 08:$43b0 gfx 0c:$5000 -> $0e,$0f; title 08:$4c1a x$4a gfx 0b:$4000 -> $07. This corroborates and extends the MAP_HEADER macro's own comment ('$80 outdoor, $6c indoor, $7b caves, $4a title'), which does not mention that there are two $80 tilesets. CONSEQUENCE, and it is why this is a claim rather than a note: metatile $11 is tiles $17-$1a with attr_a $30 (walkable) on the eleven indoor/cave maps, $0c-$0f with attr_a $c0 on the two outdoor maps, and $42-$45 with attr_a $00 on $0e/$0f — three unrelated pictures behind one index. world_census.py's first worklist summed them into a single 2654-cell row, which would have prescribed one 3D shape for all three; keyed by tileset it is correctly 2232 cells of outdoor $11 and separate rows for the rest. It also means the authoring job is 5 tilesets and 561 distinct metatiles, not the 1864 the loader reports across 16 maps.

## What would falsify it

a map whose metatile_addr matches another's while its rooms clearly use different art — that would mean the tuple is not the identity of a tileset. Also falsified if shapes.txt gains a per-tileset key and two maps in one group here need DIFFERENT placements for the same index, which would show the grouping is too coarse to author against.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12 after the staleness gate flagged it: tileset_key's neighbourhood in world_census.py moved when the tilesets were renamed from the placeholder 'outdoor-b' to the disassembly's own TOWN (claim C055), so the check was right to ask. Re-ran the grouping against the DX image: still exactly FIVE distinct (metatile_addr, count, gfx_bank, gfx_addr) tuples across 16 maps — caves 08:$4938 x$7b ($08-$0d), indoor 08:$46b0 x$6c ($02-$06), outdoor 08:$40b0 x$80 ($00,$01), town 08:$43b0 x$80 ($0e,$0f), title 08:$4c1a x$4a ($07). Membership is unchanged; only the NAME of one group changed, and it changed to the one src/data/map/headers.asm already used.
