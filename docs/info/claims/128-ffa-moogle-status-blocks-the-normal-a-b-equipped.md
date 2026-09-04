---
id: C128
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,status,moogle,input,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm#gameStateNormal, godot/game/player_status_runtime.gd#blocks_player_actions, godot/game/attack_state.gd#route_input, godot/app/native_game_session.gd#_fixed_tick, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-09-04
verified_at: 2026-09-04 16:44:57
---

## Claim

FFA Moogle status blocks the normal A/B equipped-action branch while preserving directional movement.

## Evidence

The byte-identical bank01 `gameStateNormal` path at `$4a29-$4a38` tests
`wPlayerSpecialFlags` bit 3, skips only bit-4/bit-5 action dispatch, and falls through to the d-pad
priority branch. `FfaPlayerStatusRuntime` owns the shared gate, `FfaAttackState` consumes it, and the
real-ROM production session proves an active Moogle flag cannot start the sword timeline.
Instrument I042 executes the full controlled `gameStateNormal` prefix and proves normal A dispatches,
Moogle A does not, and Moogle/Stone Right both reach the source walk branch; all four routes match
the shipping native player and attack owners.

## What would falsify it

A corrected byte-identical listing or live trace shows Moogle blocks d-pad movement, permits the normal A/B action branch, or the production session starts a sword attack while the Moogle status bit is active.

## Re-confirmed 2026-09-04

I042 supplied-ROM differential matches normal A dispatch, Moogle A suppression, and Moogle/Stone Right movement routing against the shipping native owners.
