---
id: 13
title: Map width and height were swapped in the room-pointer header
status: resolved
symptom: Non-square maps came out transposed: map $07 read as 2x16 instead of 16x2, map $09 as 4x5 instead of 5x4
tags: extraction,maps,correction
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** I decoded the 4-byte room-pointer header as [encoding, rle_size, **width**, **height**]. loadMap (bank00:272b) stores the third byte to **wMapHeight** and the fourth to **wMapWidth** — the opposite.

**Why it hid:** both maps a fixture visits ($00 = 16x16, $01 = 8x8) are SQUARE, so every check passed. It only surfaced when reading the loader to implement template maps.

**Lesson:** a verification fixture that happens to be symmetric cannot detect a transposition. When the gate only covers square cases, say so.
