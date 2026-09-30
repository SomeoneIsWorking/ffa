---
id: C128
kind: claim
status: holds
created: 2026-08-30
tags: love,status,moogle,input,S016
depends: third_party/FFA-Disassembly/src/bank01_player.asm, love/game/attack.lua, love/game/player_status.lua
reconfirmed: 2026-09-30
verified_at: 2026-09-30 00:00:00
---

## Claim

FFA Moogle status blocks the normal A/B equipped-action branch while preserving directional
movement.

## Evidence

The byte-identical bank01 `gameStateNormal` path at `$4a29-$4a38` tests `wPlayerSpecialFlags` bit 3,
skips only bit-4/bit-5 action dispatch, and falls through to the d-pad priority branch.

## What would falsify it

A corrected byte-identical listing or live trace shows Moogle blocks d-pad movement, permits the
normal A/B action branch, or the production session starts a sword attack while the Moogle status bit
is active.

## Re-confirmed 2026-09-30

`love/game/attack.lua` (`Attack:route_input`) is the single gate: it takes the special-flags argument
and suppresses the normal A/B route on `Attack.MOOGLE_FLAG` while leaving the movement route intact.
`love/selftest.lua` asserts a normal A launch, a refused A under the Moogle flag, and an accepted B,
so the gate and its non-effect on movement are both covered.
