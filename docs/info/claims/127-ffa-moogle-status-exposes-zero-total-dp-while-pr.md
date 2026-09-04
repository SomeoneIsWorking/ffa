---
id: C127
kind: claim
status: holds
created: 2026-08-30
tags: ffa,godot,status,moogle,combat,S016
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm#setupMoogStatusEffect, godot/game/player_status_runtime.gd#resolve_effective_defense, godot/app/native_game_session.gd#_refresh_player_combat_totals, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-09-04
verified_at: 2026-09-04 16:44:57
---

## Claim

FFA Moogle status exposes zero total DP while preserving the latest equipment-derived base DP, and clearing or expiry restores that base value.

## Evidence

The byte-identical bank02 routines at `$78b5-$78c5` and `$79ba-$79d1` save, zero, and restore DP,
while `$4f79-$4f8f` recomputes equipment DP through the same temporary-zero path. The production
Godot session's real-ROM checks prove infliction, active equipment recomputation, snapshot
reconstruction, item cure, and 480-tick expiry; focused runtime checks prove the composed
RNG/vitals/DP owner. Instrument I042 additionally executes the guest save/zero, second temporary
zero using a newly derived base, and clear/restore routines and matches all three projections against
the shipping Godot runtime.

## What would falsify it

A corrected byte-identical disassembly or live trace shows Moogle retains nonzero total DP, restores a stale pre-equipment value, or production contact/projectile damage reads nonzero DP while Moogle is active.

## Re-confirmed 2026-09-04

I042 supplied-ROM differential matches Moogle save/zero, re-zero with a newly derived base, and clear/restore against the shipping Godot defense projection.
