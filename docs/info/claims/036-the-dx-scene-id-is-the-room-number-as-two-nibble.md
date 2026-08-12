---
id: C036
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py
---

## Claim

The DX scene id is the ROOM NUMBER as two nibbles: scene_id = (wRoomX << 4) | wRoomY. With that, the whole page chain is ROM data — attr = image[bank $12][ ((image[bank $11][ (((map & $7f) + $41) << 8 | scene_id) - $4000 ] + $41) << 8 | [$DA00 + tile]) - $4000 ] — and the only live input left is the 256-byte $DA00 table. It also implies a map holds at most 16x16 rooms.

## Evidence

Sampled at ten points along a replay: room (11,9) -> [$C401]=$b9, (7,5) -> $75, (6,5) -> $65, and on map $07 room (1,1) -> $11. tools/extract/dx_attrs.py now derives the page from wRoomX/wRoomY instead of reading $C401 and still predicts 320/320 room cells on three scenes across two maps and three different pages ($41, $42, $46). NEGATIVE control: adding 1 to wRoomX makes it print 'DISAGREES (rom says $09)', so the agreement is not by construction.

## What would falsify it

a room whose derived page disagrees with the live [$DC00] while the game is drawing that room correctly — dx_attrs.py prints both. A map with more than 16 rooms on an axis would also break it, since the nibbles would overlap.
