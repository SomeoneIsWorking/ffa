---
id: C055
kind: claim
status: holds
created: 2026-08-12
tags: world,authoring,re,tilesets
depends: tools/extract/world_census.py#tileset_name
---

## Claim

The five tilesets are named by the disassembly itself — outdoor, indoor, title, caves, TOWN — and map $07's title tileset is not walkable world, so it does not belong in a world-coverage denominator

## Evidence

src/data/map/headers.asm writes every MAP_HEADER with its tileset SYMBOL, so no naming is inferred: tilesetGfxOutdoor/metatilesOutdoor ($80) for maps $00-$01, ...Indoor ($6c) for $02-$06, ...Title ($4a) for $07, ...Caves ($7b) for $08-$0d, and ...Town ($80) for $0e-$0f. world_census.py had called that last one 'outdoor-b' — a placeholder invented while grouping maps by table address, for a set the ROM had already named TOWN; the header table was never read. MAP $07 IS NOT WORLD. Its header carries tilesetGfxTitle/metatilesTitle, and the in-game minimap does NOT use its rooms: drawMinimap (bank00:$0de6) walks an 8x8 grid of the CURRENT map calling checkRoomVisited and drawMinimapRoomTile, while bank01:$42b2 (minimapCopyBlankTiles) borrows only the first 16 tiles of tilesetGfxTitle as blanks, with a source comment saying that tileset does not animate. So nothing about map $07's 32 rooms is a place the player stands. Its 2560 cells were dragging the world-coverage figure down by 1.4 points: 93.9% over all 16 maps versus 95.3% over the playable ones. Corroborating: map $07 is also the map whose room data the DX patch relocates to bank $18 (issue #47) and the only map whose rooms use metatile indices past its own table (1086 cells at $7d-$7f against a $4a-entry table) — three independent signs that it is not an ordinary map.

## What would falsify it

a warp, script or save state that puts the player inside map $07 with normal movement, which would make it walkable world after all; or a caller of drawMinimap that reads mapRoomPointers_07 rather than the current map's
