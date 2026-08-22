---
id: 60
title: Connected rooms cannot share one renderer palette block
status: resolved
symptom: Adjacent rooms either stayed separate or rendered with the active room colours when their meshes were combined.
tags: render,diorama,world,palette,architecture
created: 2026-08-21
updated: 2026-08-21
---

## Root cause

The old Diorama owned one terrain vertex buffer, one R8 tile atlas, and one 8x4 BG palette block.
DX palette selection is room-specific, so concatenating room vertices under the active palette would
silently recolour neighboring rooms even though their geometry aligned.

## Resolution

The renderer now uploads a bounded map-space stream of WorldChunk objects. Each chunk owns its
independently decoded room mesh, tile atlas, and palette, and is drawn with its palette uniform. The
active room is reconstructed from semantic WRAM plus the executed image and proved loader history;
neighbors use the shared ROM/DX reconstruction in `app/rom_room_scene`. Room origins are exact
multiples of 10x8 metatiles. Camera and live sprites use the same global origins.

## Evidence

The real `--dx --rom-room 0:5,6` render produced `scratch/screenshots/connected-rom.png`: 25/25
chunks, no empty seam between rooms, and visibly distinct correct neighboring palette regions. Unit
tests cover center, edge, and small-map stream bounds plus same-map camera continuity.

## Falsifier

A neighbor in the stream differs in grid/art/palette from a standalone `--rom-room` render of that
same coordinate, or a same-map room crossing resets the camera target.
