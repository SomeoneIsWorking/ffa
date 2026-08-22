---
id: C020
kind: claim
status: falsified
created: 2026-08-06
tags: render,vram
depends: src/main.cpp, src/world/diorama_mesh.cpp, src/render/diorama.cpp
reconfirmed: 2026-08-07
verified_at: 2026-08-07 09:16:37
falsified_on: 2026-08-22
---

## Claim

The diorama's terrain and character art must be taken from the live BG tilemap and OAM, not from ROM metatile tile numbers: those index a per-map graphics set that the game allocates into VRAM slots on first use.

## Evidence

Map $0d room (0,5), from a save state: ROM metatile $00 = tiles 1b 1c 1d 1e is drawn as 93 94 95 96 (+$78); $2c = bc bd be bf as a2 a3 a4 a5 (+$e6); $5b = f6 f7 f8 f9 as 97 98 99 9a (+$a1). No constant offset — VRAM slots are handed out from $80 in order of first use, so a ROM tile number cannot be resolved statically. Indexing the atlas by the ROM number drew HUD font glyphs as terrain. With the art taken from the tilemap instead, the DX cave room and the DMG interior both render the same walls, furniture, rocks and characters, in the same places, as the game's own frame for that instant (scratch/screenshots/).

## What would falsify it

if a room is found where the BG tilemap's 2x2 tile group at (cx*2, cy*2) does not correspond to the metatile the game loaded at wRoomTiles[cy*10+cx] — e.g. any room drawn with a nonzero SCX/SCY, where the mapping is not fixed

## Re-confirmed 2026-08-07

Re-verified after the diorama moved to flat/standing placement: build_scene still reads tile, palette, VRAM bank and flips from the live BG tilemap (src/main.cpp), and both verified rooms render the correct artwork — map $0d room (0,5) on DX and map $03 room (0,0) on DMG, checked against the game's own frame for the same instant. The placement rewrite changed WHERE a picture is drawn, never where the picture comes from.

## FALSIFIED 2026-08-22

The premise confused live cache addresses with source semantics. NativeBackground now reconstructs exact room art from the executed image plus named WRAM selectors, NativeActorState/NativeObjAtlas/NativeObjPaletteState retain semantic presentation history, and the strict DX replay scores actors 5/5, atlas 3168/3168 bytes, palette 64/64 without shipping tilemap/VRAM/palette-RAM/OAM reads. Video memory remains only the independent oracle.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.
