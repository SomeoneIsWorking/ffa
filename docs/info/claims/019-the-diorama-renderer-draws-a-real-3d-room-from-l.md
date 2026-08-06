---
id: C019
kind: claim
status: holds
created: 2026-08-06
tags: render
depends: src/render/diorama.cpp, src/world/diorama_mesh.cpp
---

## Claim

The diorama renderer draws a real 3D room from live game state, verifiable headlessly.

## Evidence

SDL_GPU on Vulkan renders one extruded box per metatile with a tilted perspective camera, taking the room grid from guest WRAM, passability from the ROM's metatile attributes and colour from the live CGB palettes. Offscreen render + readback means a frame can be checked without a display: the DX enemies fixture yields map $04 room (4,1) at 69 distinct colours with its purple floor and walled perimeter; the base ROM yields map $01 room (4,7) and warns that colour is unavailable rather than inventing it.

## What would falsify it

a diorama render reporting 2 or fewer distinct colours (nothing drawn), or geometry that disagrees with the room grid the state view reports
