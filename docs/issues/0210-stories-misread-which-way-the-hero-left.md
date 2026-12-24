---
id: 210
title: A room's story misread which way the hero left
status: resolved
symptom: The corridor at $08 (0,3) led north back into itself, so nobody could reach the Cyclops.
tags: love,story,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Found by the story player. FFA hands a room's script the player's direction as bits (east 1, west 2, north 4, south 8), which
become script flags 1 to 4. The remake handed its own number of the direction, 0 to 3: north read as west, south as both east and
west, and east as nothing. The corridors of the desert's cave ask that way whether to lead the player back.

`love/app/room_story_bootstrap.lua` now hands on the bits. `love/app/story_operations_selftest.lua` leaves the corridor by the north
and by the east.
