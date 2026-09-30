---
id: C129
kind: claim
status: holds
created: 2026-08-30
tags: love,player,moogle,assets,presentation,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm, third_party/FFA-Disassembly/src/bank08.asm, love/assets/player.lua, love/render/player.lua
---

## Claim

FFA Moogle presentation reuses the player metasprite and adds `$c0` to the normal direction/step
animation index, selecting source tiles `$9c-$b3` from `gfxMoogle`.

## Evidence

The byte-identical bank01 `playerSpritesLoadPlayerSpriteTiles`/`getModifiedPlayerState` path at
`$48be-$4978` adds `$c0` only for Moogle and base offsets below `$40`, then indexes the shared
`playerTileNumbers` table relative to `gfxPlayer`. All eight Moogle entries select only `$9c-$b3`,
exactly bank08 `gfxMoogle` at `$6400-$657f`.

## What would falsify it

A corrected byte-identical listing or live trace uses a different form offset/metasprite/tile range,
the decoder admits an incomplete or out-of-range Moogle pose set, or infliction/cure fails to swap
and restore the player texture.

## LÖVE status

**No LÖVE owner.** `love/assets/player.lua` decodes poses and `love/render/player.lua`
(`pose_index`) selects by facing and walking phase only; the status-driven Moogle form offset is not
implemented. Issue 0149 names the missing presentation path and the comparator to rebuild.
