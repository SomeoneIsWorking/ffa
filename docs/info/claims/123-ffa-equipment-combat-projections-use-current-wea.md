---
id: C123
kind: claim
status: holds
created: 2026-08-30
tags: godot,equipment,combat,resistance,menu,S010,S016
depends: godot/game/ffa_player_combat_inputs.gd#refresh_state, godot/game/inventory.gd#equip_equipment, godot/app/native_game_session.gd#_refresh_player_combat_totals, godot/game/session_self_test.gd#_run_real_session
reconfirmed: 2026-08-30
verified_at: 2026-08-30 10:44:49
---

## Claim

FFA equipment combat projections use current weapon offset-$d AP and offsets $b/$c attack masks, current helm/armor offset-$d DP, while getEquippedElementalResistances reads the current armor offset-$c mask twice and therefore ignores helm resistance

## Evidence

The byte-identical bank02 getters at `$6dcc-$6df3` and bank00
`getEquippedElementalResistances` at `$3dd3-$3ddd` ground the fields and armor-twice bug.
Focused combat/inventory/menu checks plus 93 production-session checks verify category routing,
Silver armor DP 14/resistance `$70`, resisted projectile power 12→9, canonical restoration, and
the current derived-only save schema.

## What would falsify it

A corrected byte-identical disassembly or live trace shows helmet resistance contributes, equipment fields use different offsets, or production selection leaves any combat projection stale.

## Re-confirmed 2026-08-30

Rechecked after Moogle projection integration: the complete Godot suite and 108-check real-ROM session still prove canonical/Silver equipment AP, DP, resistance, load restoration, and active-Moogle base/effective DP separation through the same refresh_state owner.
