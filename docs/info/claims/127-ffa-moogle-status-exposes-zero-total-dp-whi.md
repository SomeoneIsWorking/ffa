---
id: C127
kind: claim
status: holds
created: 2026-08-30
tags: love,status,moogle,combat,S016
depends: third_party/FFA-Disassembly/src/bank02_player_menus.asm, love/game/player_status.lua, love/game/player_combat.lua
---

## Claim

FFA Moogle status exposes zero total DP while preserving the latest equipment-derived base DP, and
clearing or expiry restores that base value.

## Evidence

The byte-identical bank02 routines at `$78b5-$78c5` and `$79ba-$79d1` save, zero, and restore DP,
while `$4f79-$4f8f` recomputes equipment DP through the same temporary-zero path.

## What would falsify it

A corrected byte-identical disassembly or live trace shows Moogle retains nonzero total DP, restores
a stale pre-equipment value, or a native damage path reads nonzero DP while Moogle is active.

## LÖVE status

**No LÖVE owner.** `love/game/player_combat.lua` (`refresh`) derives `total_dp` from Stamina plus
equipped helm/armor and never consults `love/game/player_status.lua`, so a Moogle-flagged player
still projects nonzero DP to every damage path. Issue 0149 names the missing projection and the
comparator to rebuild (`tools/check_player_status_consequence_oracle.py`).
