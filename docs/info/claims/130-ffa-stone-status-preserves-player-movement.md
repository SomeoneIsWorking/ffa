---
id: C130
kind: claim
status: holds
created: 2026-08-30
tags: love,player,stone,status,presentation,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm, love/assets/player.lua, love/render/player.lua, love/game/player_status.lua
---

## Claim

FFA Stone status preserves player movement and the ordinary standing/walking animation phase.

## Evidence

Byte-identical bank01 `getModifiedPlayerState` at `$4979-$4984` clears bit 4 of register C, but the
downstream sprite-table index is the independent register-B phase offset plus the low-nibble
direction. The cleared C bit is never read before C is overwritten.

## What would falsify it

A corrected byte-identical listing or live trace shows Stone changes the final player animation index,
blocks directional movement, or the renderer selects a different pose for otherwise identical normal
and Stone state.

## LÖVE status

**Satisfied by construction, not yet asserted.** `love/render/player.lua` derives the pose purely
from `simulation.walking` and `simulation.facing`, and `love/game/player_status.lua` stores Stone
without touching either, so the corrected behaviour is what the shipping renderer does. No focused
selftest pins it and no live differential exists; issue 0149 covers both.
