---
id: C040
kind: claim
status: holds
created: 2026-08-12
tags: rooms
depends: third_party/FFA-Disassembly/src/bank00.asm
---

## Claim

The room-overlay divergences are SCRIPT EXECUTION, not a decoding gap. Every cell where ROM-decoded room data differs from the running game's wRoomTiles on map $01 room (4,7) is written by scriptOpCodeSetRoomTile (bank00:$0f1e) calling setRoomTile (bank00:$2400), whose store is the `ld [HL],A` at $240f. The static room data is CORRECT; the game rewrites it by running the room's script.

## Evidence

Watching the five diverging cells during the ingame.log fixture shows all of them written by 00:$2410 (one past setRoomTile's store) after the RLE loader at $2458 had already filled them. Tracing 00:$0f1e and 00:$2400 shows five paired hits, and their DE registers are exactly the five cells known-divergences.json lists: (9,5) <- $6c, then (4,1),(5,1),(4,0),(5,0) <- $6a. setRoomTile's own header comment in the disassembly is 'A = meta tile number, DE = XY position', and getRoomMetaTilePointer ($23f1) computes wRoomTiles + D*10 + E, which matches every observed DE.

## What would falsify it

a divergent cell on any map that is NOT written by setRoomTile — watch that cell's wRoomTiles address and see who stores to it. In particular the two south-door cells (4,7)+(5,7) on maps $04 and $06 have not been traced yet; if those come from the templated door pass instead, then two mechanisms are in play and this claim covers only one.
