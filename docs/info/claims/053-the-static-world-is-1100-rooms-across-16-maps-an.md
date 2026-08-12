---
id: C053
kind: claim
status: holds
created: 2026-08-12
tags: world,census,re,authoring
depends: tools/extract/world_census.py#sweep
---

## Claim

The static world is 1100 rooms across 16 maps and 88000 cells, decoded from the ROM with no emulator — so the harvest corpus that every coverage number was built on had seen 5.6% of it

## Evidence

tools/extract/world_census.py sweeps all 16 map headers and every room in each room table, decoding via the same dispatch check_harvest_grids.py uses (decode_room_tiles for encoding 0, decode_template_room for encoding 1). Result on the base image: 1100 rooms in the tables, 1100 decoded, 0 FAILED, 88000 cells. Checked for the obvious way this number could be inflated and it is not: 0 rooms decode to all-$00, 0 rooms have a null tile pointer, and only 31 of 1100 are a single repeated metatile. Compare the harvest-driven view the project had been using — 62 rooms over 10 maps (coverage.py), 52 rooms/196 visits (check_harvest_grids.py, instrument I014) — i.e. 62 of 1100 rooms, 5.6% of the world. VARIETY IS NOT UNIFORM AND THE CELL COUNT SHOULD NOT BE READ AS 88000 INDEPENDENT DECISIONS: RLE maps ($00 $01 $0e $0f) differ from their own most-common room in ~67-75 of 80 cells, but the 11 templated maps differ in only 8-21 of 80, so most of a templated map's 64 rooms IS the shared template and authoring one of its metatiles lands on all 64 at once. BLIND SPOTS, all structural: it counts metatile INDICES and cannot know what one depicts (C022); it is the room as LOADED, before scriptOpCodeSetRoomTile edits it (C040); templated rooms decode at entry_dir=0 so door cells may differ from a given visit (C047); and a room being in the table is not a claim the player can reach it — that is reachability.py's question, deliberately not answered here.

## What would falsify it

a map header table that is not 16 entries, or any room the sweep reports decoded whose grid the game contradicts — check_harvest_grids.py scores exactly that on the rooms anyone has walked, so the two tools disagreeing on a shared room falsifies this. Also falsified if rooms in the tables turn out to be unused slots rather than real rooms: the all-$00 / null-pointer / uniform-grid checks above are what rule that out today, and a better emptiness test finding many could cut the 1100.
