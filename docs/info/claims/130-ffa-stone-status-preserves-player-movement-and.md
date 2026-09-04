---
id: C130
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,player,stone,status,presentation,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm#getModifiedPlayerState, src/app/player_status_consequence_oracle_main.cpp#observe_pose, godot/app/player_billboard.gd#present, godot/game/player_status_consequence_oracle_runner.gd#_run_pose
reconfirmed: 2026-09-04
verified_at: 2026-09-04 16:44:57
---

## Claim

FFA Stone status preserves player movement and the ordinary standing/walking animation phase.

## Evidence

Byte-identical bank01 `getModifiedPlayerState` at `$4979-$4984` clears bit 4 of register C, but the
downstream sprite-table index is the independent register-B phase offset plus the low-nibble direction.
The cleared C bit is never read before C is overwritten. Instrument I042 executes the complete
`playerSpritesLoadPlayerSpriteTiles` path for all eight Stone direction/phase cases; every final
`wPlayerAnimation` equals the corresponding normal pose, and the shipping billboard matches all eight.
The controlled `gameStateNormal` Stone-Right case also reaches the same walk branch as Moogle-Right.

## What would falsify it

A corrected byte-identical listing or live trace shows Stone changes the final player animation index,
blocks directional movement, or the production billboard selects a different pose for otherwise
identical normal and Stone state.

## Re-confirmed 2026-09-04

I042 supplied-ROM differential proves all eight Stone direction/phase animations equal normal and rejects the forced-standing mutation.
