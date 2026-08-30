---
id: C129
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,player,moogle,assets,presentation,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm#getModifiedPlayerState, godot/assets/ffa_player_decoder.gd#decode_pose_set, godot/assets/ffa_asset_cache.gd#_build_bundle, godot/app/player_billboard.gd#present, godot/app/native_game_session.gd#_update_presentation, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-08-30
verified_at: 2026-08-30 11:19:47
---

## Claim

FFA Moogle presentation reuses the player metasprite and adds `$c0` to the normal direction/step
animation index, selecting source tiles `$9c-$b3` from `gfxMoogle`.

## Evidence

The byte-identical bank01 `playerSpritesLoadPlayerSpriteTiles`/`getModifiedPlayerState` path at
`$48be-$4978` adds `$c0` only for Moogle and base offsets below `$40`, then indexes the shared
`playerTileNumbers` table relative to `gfxPlayer`. All eight Moogle entries select only `$9c-$b3`,
exactly bank08 `gfxMoogle` at `$6400-$657f`. The private schema-v2 cache test proves all 16 normal/
Moogle poses and the full source range; the production session proves infliction swaps to a cached
Moogle texture and cure restores the cached base texture.

## What would falsify it

A corrected byte-identical listing or live trace uses a different form offset/metasprite/tile range, the cache admits an incomplete or out-of-range Moogle pose set, or production infliction/cure fails to swap and restore the player texture.

## Re-confirmed 2026-08-30

2026-08-30 ./scripts/verify.py passed every Godot test including the 13-case real-ROM asset-cache self-test and 108-check production session; exact ROM, 480-case NPC, 8-case shield, 52 CTest, 16 native self-test, and 57-file clang-tidy gates also passed. ./run.sh launched the Godot product with the supplied ROM/cache and was stopped by exact PTY interrupt.
