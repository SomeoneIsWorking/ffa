---
id: C128
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,status,moogle,input,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm#gameStateNormal, godot/game/player_status_runtime.gd#blocks_player_actions, godot/game/attack_state.gd#route_input, godot/app/native_game_session.gd#_fixed_tick, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-08-30
verified_at: 2026-08-30 10:58:03
---

## Claim

FFA Moogle status blocks the normal A/B equipped-action branch while preserving directional movement.

## Evidence

The byte-identical bank01 `gameStateNormal` path at `$4a29-$4a38` tests
`wPlayerSpecialFlags` bit 3, skips only bit-4/bit-5 action dispatch, and falls through to the d-pad
priority branch. `FfaPlayerStatusRuntime` owns the shared gate, `FfaAttackState` consumes it, and the
real-ROM production session proves an active Moogle flag cannot start the sword timeline.

## What would falsify it

A corrected byte-identical listing or live trace shows Moogle blocks d-pad movement, permits the normal A/B action branch, or the production session starts a sword attack while the Moogle status bit is active.

## Re-confirmed 2026-08-30

The final complete verifier passes all Godot tests including the 46-check input suite and 108-check real-ROM session, plus 52/52 CTest, exact mutation-sensitive oracles, and the all-file tidy pass. Production Moogle status blocks sword dispatch while the source-proven d-pad path remains owned by ordinary movement.
