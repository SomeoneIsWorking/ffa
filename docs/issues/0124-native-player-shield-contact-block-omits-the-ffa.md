---
id: 124
title: Native player shield contact block omits the FFA post-block reaction
status: resolved
symptom: A frontal element-matching contact is blocked before damage, but the native session does not yet apply bank03:$469b..$46d0 runtime delay, damage-timer, collision-class, push, and direction side effects.
tags: love,native-game,combat,shield,contact,reaction,ffa,s016
created: 2026-08-30
updated: 2026-10-04
---

## Root cause

`FfaPlayerShieldBlock.contact` owns the decision only, and `NativeGameSession._apply_enemy_contact_damage` returns immediately on that decision. No native owner yet maps the source post-block mutations after bank03 has passed through `checkObjectsCollisionDirection` and several B/C save/restore/swap operations.

## Required proof

Establish the exact affected object IDs and resulting runtime/object bytes with a live guest trace, then map the evidenced delay, +8 timer, collision-class, push, and direction changes into the existing target/actor/player owners without guessing or duplicating physics.

### Resolution (2026-08-30)
The byte-identical guest oracle now covers all four cardinal directions and boundary-blocked/successful pushes. The native reaction applies both target timers, collision class, speed-scaled push, target direction, and player direction bit through the production roster/actor/player owners; 8/8 live differential cases are exact and a mutation is rejected.

## LÖVE product status (2026-09-30)

The LÖVE owner now exists and is differentially re-verified: `love/game/player_shield_contact_reaction.lua` matches the same guest producer 8/8 (issue 0147). The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py` is the gate over this entry.

## Resolution (2026-10-04) — wired from the session, and a correction to the recorded gap

**Correction first.** The re-frontier gap said `love/game/attack_runtime.lua` returns immediately on
`hit.shielded` and that is the disconnect. That line **must keep returning**, and wiring the reaction there
would have made the game push NPCs FFA never pushes: `hit.shielded` is the *target NPC's* directional shield
refusing the player's **attack object** — the `.weapon` branch, which ends at `.immune` (`$47eb-$47fc`)
with the pending damage cleared, SFX `$15` and return `$40`, and **never pushes**. The gap named the wrong
owner. `attack_runtime.lua` is unchanged, net zero.

The reaction is a **different object pair**: the player's *body* (object 4, class `$c9`) touching a
damage-on-touch NPC. New `love/game/player_shield_contact_session.lua` owns that composed pass and is the
product's only caller of the 8/8-verified reaction owner, reproducing bank02 `$4244 checkNpcsForCollisions`
→ `$42a5 .npcDamageOnTouch` → bank03 `$4641 .player` → `$4661-$4699` decision → `$469b-$46d0` transition.

**The per-tick call site is now in `App:update`,** immediately after `simulation:tick` and before
`activate_room`, because the guest runs the scan from `moveObject` (`$0988`) when the player's body moves.
That required the two things the session did not have:

1. **A player object-direction byte owner.** The record is
   `{object_id = 4, collision_flags = 0xC9, direction, position}`. Its direction byte is two independent
   things: the facing nibble (bank03 `$4694` masks it with `$0f`) and bit `$40`, the pushed bit the
   reaction sets at `$46c5-$46ce`. Rewriting a facing must keep `$40`, or the player stops reading as
   pushed the moment they turn. `ShieldContactSession.face(record, facing)` is the single owner of that
   algebra and the nibble values are `CollisionDirection`'s, so the encoding is not restated in `app.lua`.
2. **The authored position and floor query**, both already reachable from `App` via
   `world:room_position` / `world:source_pixel_position` / `world:floor_for_step`.

`love/app_selftest.lua` asserts the wiring rather than assuming it: the pass holds the session's *own*
record (`app.shield_contact.player == app.player_object`, so it is not a parallel copy), the class and object
id are `$c9` and 4, each of the four facings yields `CollisionDirection`'s nibble, and the `$40` pushed bit
survives a facing change.

**Two evidence corrections found in the reserved oracle, recorded here rather than silently fixed:**
bank00 `$039a`'s header comment says "direction b travels to reach c" but the code returns **c→b**; and
`$4694` reads **npcStatsTable** byte 6 (`wNpcRuntimeData+$10` is the stat-row pointer per `memory.asm`),
not NPC_DATA byte 5. `ShieldBlock.contact` therefore takes `target.stats.touch_damage_elements`.

**Disjointness with 0142/0143, checked rather than assumed:** 0143's section *is*
`attack_runtime:_apply_hit` (the attack-wide hit latch and `$47eb` immunity-without-recovery) and 0142 is
`begin`/`_reset`/`is_active` completion publication. Both are the same function neighbourhood and both were
deliberately left untouched — that is 0153's territory and would need its own differential. `damage_reaction.lua`
is untouched too: the guest's contact path sets timer `1` and never enters recovery.

Acceptance: `tools/check_player_shield_contact_oracle.py` **8/8** with its mutation rejected,
`tools/check_npc_damage_recovery_oracle.py` **1,241/1,241**, and the new
`player_shield_contact_session_selftest` **15/15** mutations rejected — including dropped publication, a
dropped `$40` bit, a push direction re-derived from the facing, the overlap gate turned off, a reversed scan
order, a defeated object accepted, always-shielded, each of the three decision gates removed, a reversed
direction, a raised behaviour limit and a dropped `$80` contact element.
