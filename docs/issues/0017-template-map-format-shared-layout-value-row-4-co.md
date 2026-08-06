---
id: 17
title: Template map format: shared layout + (value, row<<4|col) overrides
status: resolved
symptom: Template maps decoded at 1/80 — worse than the 33/80 you get by guessing
tags: extraction,maps,template
created: 2026-08-06
updated: 2026-08-06
---

**The earlier reading was wrong in one specific way.** `getRoomPointerTemplatedRoom`'s `+$1a` IS real, and so is the dereference — but what sits at room_addr+4 is not a per-room pointer. It is **one shared RLE stream for the entire map**, and the 26 bytes after it are the gap before the room-entry table.

**Layout:**
- +0  `db encoding, rle_size, height, width`
- +4  `dw template stream` — shared by every room in the map
- +6  24 bytes, not yet identified
- +30 room entries, 4 bytes: `dw script, dw room data`

**Room data:** 4 door bytes (the `ld B,$04` loop in loadRoomMetaTilesTemplated), then `(metatile, packedYX)` pairs where `packedYX = row << 4 | col` — the same packing as the SCRIPT_AT_POS macro — terminated by a value with bit 7 set (valid indices are all < $80 on these maps).

**How it was cracked:** by harvesting three real template rooms from the running game and diffing them against the shared template. The 21 differing cells lined up byte-for-byte with the pair list. Reading the assembly alone had produced a confident wrong answer twice.
