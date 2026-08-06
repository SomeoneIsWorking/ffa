---
id: 14
title: Templated maps: room entry points to a SHARED tile stream, and the pointer table is offset by $1a
status: resolved
symptom: Template-encoded maps (9 of 16) could not be decoded
tags: extraction,maps,template
created: 2026-08-06
updated: 2026-08-06
---

**Two things differ from RLE maps, both read from bank00:**

1. `getRoomPointerTemplatedRoom` (00:25d1) adds **$1a (26)** to the pointer-table base; `getRoomPointerRLERoom` (00:25f6) does not. Templated maps carry a 26-byte block between the 4-byte header and the room pointers.

2. `loadRoomMetaTilesTemplated` (00:255d) does `ld A,[HL+] / ld H,[HL] / ld L,A` before calling loadRoomMetaTilesRLE — the room entry's first two bytes are a POINTER to a shared RLE stream (several rooms reuse one template), followed by up to four door override bytes.

**Doors:** `doorMetatileLocation` (00:221d) gives the wRoomTiles addresses each door writes — north (4,0)+(5,0), south (4,7)+(5,7), west (0,3)+(0,4), east (9,3)+(9,4). Two of the five unexplained divergences in map $01 room (4,7) are exactly the north door cells, which is the strongest lead on frontier step `room-overlays`.
