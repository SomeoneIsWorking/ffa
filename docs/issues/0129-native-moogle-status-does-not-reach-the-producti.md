---
id: 129
title: Native Moogle status does not reach the production action gate
status: resolved
symptom: The pure player attack rule blocks Moogle bit 3, but native_game_session calls PlayerState.tick without status flags, so transformed players can still start sword attacks.
tags: godot,player,status,moogle,input,combat,S016
created: 2026-08-30
updated: 2026-08-30
---

Root cause: bank01 `gameStateNormal` reads `wPlayerSpecialFlags` bit 3 at `$4a29-$4a36` and
skips both A/B equipped-action edges while still entering the d-pad path. `FfaAttackState` already
ports that gate, but `native_game_session.gd` omitted the fourth `PlayerState.tick` argument and
therefore always supplied zero. Proper fix: project the authoritative Moogle status bit into the
existing action gate, keep movement unchanged, exercise production attack suppression plus cure/
expiry restoration, and retain the adapted dedicated item/spell keys as their separately documented
host controls.

### Resolution (2026-08-30)
Projected the authoritative Moogle bit into `PlayerState.tick`, centralized the action predicate in
`player_status_runtime.gd`, and verified that the production session rejects a sword edge while
transformed. Directional movement remains unchanged, matching bank01 `gameStateNormal`; adapted
dedicated item/spell host keys remain separate controls. Also removed a false whole-tick Heal RNG
assertion because NPC updates share that RNG; the shipping effect controller remains directly
bracketed by its focused unchanged-RNG test.
